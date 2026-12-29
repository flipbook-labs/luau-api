local fs = require("@std/fs")
local json = require("@std/json")
local path = require("@std/path")
local process = require("@std/process")
local system = require("@std/system")

local createTempDir = require("./createTempDir")
local detectRojoProject = require("./detectRojoProject")
local extractDocsFromSource = require("./extractDocsFromSource")
local extractExportNamesFromSource = require("./extractExportNamesFromSource")
local extractTypesFromSource = require("./extractTypesFromSource")
local parseAnnotatedExports = require("./parseAnnotatedExports")
local parseAnnotatedLocals = require("./parseAnnotatedLocals")
local probeValueExports = require("./probeValueExports")
local readProjectAliases = require("./readProjectAliases")
local types = require("@root/types")

local GLOBAL_TYPES_URL = "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.lua"

local function downloadGlobalDefs(): string
	local defsPath = path.format(path.join(system.tmpdir(), "globalTypes.d.luau"))
	local result = process.run({
		"curl",
		"-fsSL",
		"-o",
		defsPath,
		GLOBAL_TYPES_URL,
	})
	if not result.ok then
		error(`Failed to download globalTypes.d.luau: {result.stderr}`)
	end
	return defsPath
end

local function resolveModuleFile(basePath: string): string?
	local direct = `{basePath}.luau`
	if fs.exists(direct) then
		return direct
	end
	local initFile = path.format(path.join(basePath, "init.luau"))
	if fs.exists(initFile) then
		return initFile
	end
	if fs.exists(basePath) then
		return basePath
	end
	return nil
end

local function resolveSpecifier(specifier: string, fromFile: string, aliases: { [string]: string }): string?
	if specifier:sub(1, 6) == "@self/" then
		local rest = specifier:sub(7)
		local baseDir = path.format(path.dirname(fromFile))
		return resolveModuleFile(path.format(path.join(baseDir, rest)))
	elseif specifier:sub(1, 2) == "./" or specifier:sub(1, 3) == "../" then
		local baseDir = path.format(path.dirname(fromFile))
		return resolveModuleFile(path.format(path.join(baseDir, specifier)))
	end

	local aliasName, rest = specifier:match("^@([^/]+)/(.*)$")
	if aliasName and rest then
		local aliasDir = aliases[aliasName]
		if aliasDir then
			return resolveModuleFile(path.format(path.join(aliasDir, rest)))
		end
	end

	return nil
end

local function writeTempLuaurc(tmpDir: string, aliases: { [string]: string }): string
	local luaurcPath = path.format(path.join(tmpDir, ".luaurc"))
	local aliasObject: { [string]: json.Value } = table.clone(aliases) :: { [string]: json.Value }

	local content = json.serialize(
		json.object({
			languageMode = "strict",
			aliases = json.object(aliasObject),
		}),
		true
	)
	fs.writeStringToFile(luaurcPath, `{content}\n`)
	return luaurcPath
end

local function generateSourcemap(repoDir: string, tmpDir: string, projectFile: string): string
	local sourcemapPath = path.format(path.join(tmpDir, "sourcemap.json"))
	local result = process.run({
		"rojo",
		"sourcemap",
		projectFile,
		"-o",
		sourcemapPath,
	}, {
		cwd = repoDir,
	})
	if not result.ok then
		error(`rojo sourcemap failed: {result.stderr}`)
	end
	return sourcemapPath
end

local function runLuauLspAnnotate(
	repoDir: string,
	targetFile: string,
	luaurcPath: string,
	defsPath: string?,
	sourcemapPath: string?,
	isRobloxProject: boolean
): string
	-- The sourcemap lists files relative to the project root, so luau-lsp has
	-- to run from there to match them.
	local command: { string } = {
		"luau-lsp",
		"analyze",
		`--base-luaurc={luaurcPath}`,
	}
	if defsPath then
		table.insert(command, `--defs={defsPath}`)
	end
	if sourcemapPath then
		table.insert(command, `--sourcemap={sourcemapPath}`)
	end
	if not isRobloxProject then
		table.insert(command, "--platform=standard")
	end
	table.insert(command, "--annotate")
	table.insert(command, targetFile)

	local result = process.run(command, {
		cwd = repoDir,
	})
	return result.stdout
end

--[[
	When a module defines a runtime schema and exports its type with
	`export type X = typeof(X)`, luau-lsp prints the local `X` under that alias
	name, which hides its fields. Copying the module with those `export type`
	lines commented out makes luau-lsp print the full structural types instead.

	The copy lives in a temporary folder, so alias requires inside it resolve
	back into the checkout through the temporary `.luaurc`.
]]
local function stripTypeofExportAliases(source: string): string
	local lines = source:split("\n")
	for index, line in lines do
		if line:match("^%s*export%s+type%s+[%a_][%w_]*%s*=%s*typeof%s*%(") then
			lines[index] = `-- {line}`
		end
	end
	return table.concat(lines, "\n")
end

local function formatPropertyAccess(name: string): string
	if name:match("^[%a_][%w_]*$") then
		return `.{name}`
	end
	return `[{string.format("%q", name)}]`
end

local function buildEntryRequireSpecifier(entryRelPath: string, hasSrcDir: boolean): string
	local normalized = entryRelPath:gsub("^%./", ""):gsub("%.luau$", "")
	if hasSrcDir and normalized:sub(1, 4) == "src/" then
		return `@root/{normalized:sub(5)}`
	end
	return `@repo/{normalized}`
end

local function extractApiSurface(
	repoDir: string,
	entryRelPath: string,
	refLabel: string,
	options: types.ExtractOptions?
): types.ApiSurface
	local projectFile = detectRojoProject(repoDir, if options then options.projectFile else nil)
	local hasWally = fs.exists(path.join(repoDir, "wally.toml"))
	local isRobloxProject = projectFile ~= nil or hasWally
	local defsPath = if options and options.defsPath
		then options.defsPath
		elseif isRobloxProject then downloadGlobalDefs()
		else nil

	local tmpDir = createTempDir("luau-api-extract")

	local ok, surfaceOrErr = pcall(function(): types.ApiSurface
		local aliases = readProjectAliases(repoDir)
		local luaurcPath = writeTempLuaurc(tmpDir, aliases)
		local sourcemapPath = if projectFile then generateSourcemap(repoDir, tmpDir, projectFile) else nil

		local entryFullPath = path.format(path.join(repoDir, entryRelPath))
		local probePath = path.format(path.join(tmpDir, "probe.luau"))
		local hasSrcDir = fs.exists(path.join(repoDir, "src"))
		local requireSpecifier = buildEntryRequireSpecifier(entryRelPath, hasSrcDir)
		fs.writeStringToFile(probePath, `local API = require("{requireSpecifier}")\nreturn API\n`)

		local annotatedEntry =
			runLuauLspAnnotate(repoDir, probePath, luaurcPath, defsPath, sourcemapPath, isRobloxProject)
		local values, valueWarnings = parseAnnotatedExports(annotatedEntry, "API")

		--[[
			When any exported member has a recursive type that `luau-lsp --annotate`
			cannot print (such as `React.ReactNode`), annotating the whole `API`
			table aborts with empty stdout. Fall back to probing individual members
			without binding the full export table to a local.
		]]
		if annotatedEntry:match("%S") == nil and fs.exists(entryFullPath) then
			local exportNames = extractExportNamesFromSource(fs.readFileToString(entryFullPath))
			if exportNames and #exportNames > 0 then
				local batchCounter = 0
				values, valueWarnings = probeValueExports(exportNames, function(batch: { string })
					batchCounter += 1
					local lines: { string } = {}
					local returns: { string } = {}
					for index, name in batch do
						local binding = `__export_{index}`
						table.insert(
							lines,
							`local {binding} = require("{requireSpecifier}"){formatPropertyAccess(name)}`
						)
						table.insert(returns, binding)
					end
					table.insert(lines, `return {table.concat(returns, ", ")}`)

					local batchProbePath = path.format(path.join(tmpDir, `probe_batch_{batchCounter}.luau`))
					fs.writeStringToFile(batchProbePath, `{table.concat(lines, "\n")}\n`)

					local annotatedBatch = runLuauLspAnnotate(
						repoDir,
						batchProbePath,
						luaurcPath,
						defsPath,
						sourcemapPath,
						isRobloxProject
					)
					if annotatedBatch:match("%S") == nil then
						return nil
					end

					local parsedLocals = parseAnnotatedLocals(annotatedBatch)
					local resolved: { [string]: types.TypeExpr } = {}
					for index, name in batch do
						local parsedType = parsedLocals[`__export_{index}`]
						if parsedType then
							resolved[name] = parsedType
						end
					end
					return resolved
				end)
			end
		end

		local typeofCache: { [string]: { [string]: types.TypeExpr } } = {}
		local shadowCounter = 0

		local function resolveTypeof(modulePath: string, expressionName: string): types.TypeExpr?
			local cached = typeofCache[modulePath]
			if not cached then
				local source = fs.readFileToString(modulePath)
				shadowCounter += 1
				local shadowPath = path.format(path.join(tmpDir, `typeof_shadow_{shadowCounter}.luau`))
				fs.writeStringToFile(shadowPath, stripTypeofExportAliases(source))

				local annotatedShadow =
					runLuauLspAnnotate(repoDir, shadowPath, luaurcPath, defsPath, sourcemapPath, isRobloxProject)
				cached = parseAnnotatedLocals(annotatedShadow)
				typeofCache[modulePath] = cached
			end
			return cached[expressionName]
		end

		local sourceLookup: types.SourceLookup = {
			readFile = function(filePath: string): string?
				if not fs.exists(filePath) then
					return nil
				end
				return fs.readFileToString(filePath)
			end,
			resolveModule = function(specifier: string, fromPath: string): string?
				return resolveSpecifier(specifier, fromPath, aliases)
			end,
			resolveTypeof = resolveTypeof,
		}

		local exportedTypes, typeWarnings = extractTypesFromSource(entryFullPath, sourceLookup)
		local extractedDocs = extractDocsFromSource(entryFullPath, sourceLookup)

		local repoPrefix = `{repoDir}/`
		local function normalizeLocation(location: types.SourceLocation?): types.SourceLocation?
			if not location then
				return nil
			end
			local prefixAt, prefixEnd = location.file:find(repoPrefix, 1, true)
			return {
				file = if prefixAt == 1 and prefixEnd then location.file:sub(prefixEnd + 1) else location.file,
				line = location.line,
			}
		end

		for name, valueExport in values do
			local valueDoc = extractedDocs.values[name]
			if valueDoc then
				valueExport.doc = valueDoc.doc
				valueExport.location = normalizeLocation(valueDoc.location)
				valueExport.category = valueDoc.category
			end
		end

		for name, typeExport in exportedTypes do
			local typeDoc = extractedDocs.types[name]
			if typeDoc then
				typeExport.doc = typeDoc.doc
				typeExport.location = normalizeLocation(typeDoc.location)
			end
		end

		-- Warnings name files relative to the checkout, so the baseline and the
		-- working tree word the same problem the same way.
		local warnings: { types.ApiWarning } = {}
		for _, warningList in { valueWarnings, typeWarnings } do
			for _, warning in warningList do
				local prefixAt, prefixEnd = warning.message:find(repoPrefix, 1, true)
				table.insert(warnings, {
					exportKind = warning.exportKind,
					exportName = warning.exportName,
					message = if prefixAt and prefixEnd
						then warning.message:sub(1, prefixAt - 1) .. warning.message:sub(prefixEnd + 1)
						else warning.message,
				})
			end
		end

		return {
			schemaVersion = 1,
			entryModule = entryRelPath,
			ref = refLabel,
			doc = extractedDocs.moduleDoc,
			values = values,
			types = exportedTypes,
			warnings = warnings,
		}
	end)

	fs.removeDirectory(tmpDir, {
		recursive = true,
	})

	if not ok then
		error(surfaceOrErr)
	end
	return surfaceOrErr :: types.ApiSurface
end

return extractApiSurface
