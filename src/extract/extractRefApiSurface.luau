local fs = require("@std/fs")
local path = require("@std/path")
local process = require("@std/process")

local createTempDir = require("./createTempDir")
local detectRojoProject = require("./detectRojoProject")
local extractApiSurface = require("./extractApiSurface")
local types = require("@root/types")

local function runOrError(args: { string }, cwd: string)
	local result = process.run(args, {
		cwd = cwd,
	})
	if not result.ok then
		error(`{table.concat(args, " ")} failed: {result.stderr}`)
	end
end

--[[
	luau-lsp needs the baseline's dependencies, with their types, to resolve its
	exports the same way it resolves the working tree's. Without them every
	package type comes out as `any`, and the diff reports changes that aren't
	real.
]]
local function installDependencies(checkoutDir: string, options: types.ExtractOptions?)
	local hasWally = fs.exists(path.join(checkoutDir, "wally.toml"))
	if hasWally then
		runOrError({
			"wally",
			"install",
		}, checkoutDir)

		local projectFile = detectRojoProject(checkoutDir, if options then options.projectFile else nil)
		if projectFile then
			runOrError({
				"rojo",
				"sourcemap",
				projectFile,
				"-o",
				"sourcemap.json",
			}, checkoutDir)

			if fs.exists(path.join(checkoutDir, "Packages")) then
				runOrError({
					"wally-package-types",
					"--sourcemap",
					"sourcemap.json",
					"Packages",
				}, checkoutDir)
			end
		end
	elseif fs.exists(path.join(checkoutDir, "pkg.luau")) then
		runOrError({
			"lute",
			"pkg",
			"install",
			"--vendor",
		}, checkoutDir)
	end
end

local function extractRefApiSurface(
	repoRoot: string,
	ref: string,
	entryRelPath: string,
	options: types.ExtractOptions?
): types.ApiSurface
	local checkoutDir = createTempDir("luau-api-base")
	runOrError({
		"git",
		"worktree",
		"add",
		"--detach",
		checkoutDir,
		ref,
	}, repoRoot)

	local ok, surfaceOrErr = pcall(function(): types.ApiSurface
		installDependencies(checkoutDir, options)
		return extractApiSurface(checkoutDir, entryRelPath, ref, options)
	end)

	process.run({
		"git",
		"worktree",
		"remove",
		"--force",
		checkoutDir,
	}, {
		cwd = repoRoot,
	})

	if not ok then
		error(surfaceOrErr)
	end
	return surfaceOrErr :: types.ApiSurface
end

return extractRefApiSurface
