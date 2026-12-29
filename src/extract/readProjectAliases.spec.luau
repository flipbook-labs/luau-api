local assert = require("@std/test/assert")
local fs = require("@std/fs")
local path = require("@std/path")
local process = require("@std/process")
local test = require("@std/test")

local createTempDir = require("./createTempDir")
local readProjectAliases = require("./readProjectAliases")

local function withTempRepo(files: { [string]: string }, dirs: { string }, callback: (repoDir: string) -> ())
	local tmpDir = createTempDir("luau-api-test-aliases")
	for _, relDir in dirs do
		fs.createDirectory(path.join(tmpDir, relDir), {
			makeParents = true,
		})
	end
	for relPath, content in files do
		local fullPath = path.format(path.join(tmpDir, relPath))
		local parent = path.dirname(fullPath)
		if parent then
			fs.createDirectory(parent, {
				makeParents = true,
			})
		end
		fs.writeStringToFile(fullPath, content)
	end

	local ok, err = pcall(callback, tmpDir)
	fs.removeDirectory(tmpDir, {
		recursive = true,
	})
	if not ok then
		error(err)
	end
end

test.suite("readProjectAliases", function(suite)
	suite:case("reads declared aliases from .config.luau and entry folder without inventing extra ones", function()
		withTempRepo({
			[".config.luau"] = [[
return {
	luau = {
		aliases = {
			std = "~/.lute/typedefs/1.0.1/std",
			lpm = "./.lpm",
			["custom-lib"] = "./libs/custom",
		},
	},
}
]],
			["src/.config.luau"] = [[
return {
	luau = {
		aliases = {
			root = "./",
		},
	},
}
]],
		}, { "src", ".lpm", "Packages" }, function(repoDir)
			local aliases = readProjectAliases(repoDir, "src/init.luau")

			assert.eq(aliases.std, path.format(path.join(process.homedir(), ".lute/typedefs/1.0.1/std")))
			assert.eq(aliases.lpm, path.format(path.join(repoDir, ".lpm")))
			assert.eq(aliases["custom-lib"], path.format(path.join(repoDir, "libs/custom")))
			assert.eq(aliases.root, path.format(path.join(repoDir, "src")))
			assert.eq(aliases.pkg, nil)
			assert.eq(aliases.repo, nil)
		end)
	end)

	suite:case("reads declared aliases from .luaurc without fabricating defaults", function()
		withTempRepo({
			[".luaurc"] = '{"aliases":{"shared":"./shared"}}',
		}, {}, function(repoDir)
			local aliases = readProjectAliases(repoDir)

			assert.eq(aliases.shared, path.format(path.join(repoDir, "shared")))
			assert.eq(aliases.root, nil)
			assert.eq(aliases.repo, nil)
			assert.eq(aliases.pkg, nil)
			assert.eq(aliases.lpm, nil)
		end)
	end)

	suite:case("resolves nearest nested .config.luau aliases per requiring module", function()
		withTempRepo({
			["src/.config.luau"] = [[
return {
	luau = {
		aliases = {
			root = "./",
		},
	},
}
]],
			[".lpm/dep@v1.0.0/src/.config.luau"] = [[
return {
	luau = {
		aliases = {
			root = "./",
		},
	},
}
]],
			[".lpm/dep@v1.0.0/src/nested/mod.luau"] = "return {}",
		}, { "src", ".lpm/dep@v1.0.0/src/nested" }, function(repoDir)
			local entryAliases = readProjectAliases(repoDir, "src/init.luau")
			local depAliases = readProjectAliases(repoDir, ".lpm/dep@v1.0.0/src/nested/mod.luau")

			assert.eq(entryAliases.root, path.format(path.join(repoDir, "src")))
			assert.eq(depAliases.root, path.format(path.join(repoDir, ".lpm/dep@v1.0.0/src")))
		end)
	end)
end)
