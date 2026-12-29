local assert = require("@std/test/assert")
local fs = require("@std/fs")
local path = require("@std/path")
local test = require("@std/test")

local createTempDir = require("./createTempDir")
local detectRojoProject = require("./detectRojoProject")

local function withTempRepo(files: { [string]: string }, callback: (repoDir: string) -> ())
	local tmpDir = createTempDir("luau-api-test-rojo")
	for relPath, content in files do
		local fullPath = path.format(path.join(tmpDir, relPath))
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

test.suite("detectRojoProject", function(suite)
	suite:case("prefers build.project.json over default.project.json", function()
		withTempRepo({
			["build.project.json"] = "{}",
			["default.project.json"] = "{}",
		}, function(repoDir)
			assert.eq(detectRojoProject(repoDir), "build.project.json")
		end)
	end)

	suite:case("falls back to default.project.json when build.project.json is absent", function()
		withTempRepo({
			["default.project.json"] = "{}",
		}, function(repoDir)
			assert.eq(detectRojoProject(repoDir), "default.project.json")
		end)
	end)

	suite:case("returns nil for pure Luau repos without a Rojo project file", function()
		withTempRepo({
			["pkg.luau"] = "return {}",
		}, function(repoDir)
			assert.eq(detectRojoProject(repoDir), nil)
		end)
	end)

	suite:case("uses an explicit project file and errors when it does not exist", function()
		withTempRepo({
			["custom.project.json"] = "{}",
		}, function(repoDir)
			assert.eq(detectRojoProject(repoDir, "custom.project.json"), "custom.project.json")

			local ok, err = pcall(detectRojoProject, repoDir, "missing.project.json")
			assert.eq(ok, false)
			assert.strContains(`{err}`, "missing.project.json")
		end)
	end)
end)
