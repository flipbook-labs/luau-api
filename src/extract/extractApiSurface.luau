local fs = require("@std/fs")
local json = require("@std/json")
local path = require("@std/path")
local process = require("@std/process")

local ExportKind = require("@root/enums/ExportKind")
local createTempDir = require("./createTempDir")
local extractDocsFromSource = require("./extractDocsFromSource")
local extractExportNamesFromSource = require("./extractExportNamesFromSource")
local extractTypesFromSource = require("./extractTypesFromSource")
local formatDeclaration = require("@root/format/formatDeclaration")
local parseAnnotatedExports = require("./parseAnnotatedExports")
local parseAnnotatedLocals = require("./parseAnnotatedLocals")
local prepareShadowSource = require("./prepareShadowSource")
local probeValueExports = require("./probeValueExports")
local readProjectAliases = require("./readProjectAliases")
local types = require("@root/types")

local PROBE_REPO_ALIAS = "__luau_api_repo"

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

local function writeTempLuaurc(luaurcPath: string, repoDir: string, aliases: { [string]: string }): string
	local aliasObject: { [string]: json.Value } = table.clone(aliases) :: { [string]: json.Value }
	aliasObject[PROBE_REPO_ALIAS] = repoDir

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

local function resolveOptionalPath(repoDir: string, filePath: string?): string?
	if not filePath then
		return nil
	end
	local resolved = if path.isAbsolute(filePath)
		then filePath
		else path.format(path.normalize(path.join(repoDir, filePath)))
	if not fs.exists(resolved) then
		error(`File not found: {filePath}`)
	end
	return resolved
end

local function runLuauLspAnnotate(
	repoDir: string,
	targetFile: string,
	luaurcPath: string,
	defsPath: string?,
	sourcemapPath: string?,
	settingsPath: string?,
	platform: string?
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
	if settingsPath then
		table.insert(command, `--settings={settingsPath}`)
	end
	if platform then
		table.insert(command, `--platform={platform}`)
	end
	table.insert(command, "--annotate")
	table.insert(command, targetFile)

	local result = process.run(command, {
		cwd = repoDir,
	})
	return result.stdout
end

local function formatPropertyAccess(name: string): string
	if name:match("^[%a_][%w_]*$") then
		return `.{name}`
	end
	return `[{string.format("%q", name)}]`
end

local function buildEntryRequireSpecifier(entryRelPath: string): string
	local normalized = entryRelPath:gsub("^%./", ""):gsub("%.luau$", "")
	return `@{PROBE_REPO_ALIAS}/{normalized}`
end

local function extractApiSurface(
	repoDir: string,
	entryRelPath: string,
	refLabel: string,
	options: types.ExtractOptions?
): types.ApiSurface
	local resolvedRepoDir = path.format(path.resolve(repoDir))
	local defsPath = resolveOptionalPath(resolvedRepoDir, if options then options.defsPath else nil)
	local settingsPath = resolveOptionalPath(resolvedRepoDir, if options then options.settingsPath else nil)
	local sourcemapPath = if options and options.sourcemapPath
		then resolveOptionalPath(resolvedRepoDir, options.sourcemapPath)
		else nil
	if not sourcemapPath then
		local defaultSourcemap = path.join(resolvedRepoDir, "sourcemap.json")
		if fs.exists(defaultSourcemap) then
			sourcemapPath = path.format(defaultSourcemap)
		end
	end

	local platform = if options and options.platform
		then options.platform
		elseif sourcemapPath or defsPath then "roblox"
		else "standard"

	local tmpDir = createTempDir("luau-api-extract")

	local ok, surfaceOrErr = pcall(function(): types.ApiSurface
		local aliasCache: { [string]: { [string]: string } } = {}
		local function getAliasesForFile(filePath: string): { [string]: string }
			local dir = path.format(path.dirname(filePath))
			local cached = aliasCache[dir]
			if not cached then
				cached = readProjectAliases(resolvedRepoDir, dir)
				aliasCache[dir] = cached
			end
			return cached
		end

		local entryFullPath = path.format(path.join(resolvedRepoDir, entryRelPath))
		local entryAliases = getAliasesForFile(entryFullPath)
		local luaurcPath = writeTempLuaurc(path.format(path.join(tmpDir, ".luaurc")), resolvedRepoDir, entryAliases)

		local probePath = path.format(path.join(tmpDir, "probe.luau"))
		local requireSpecifier = buildEntryRequireSpecifier(entryRelPath)
		fs.writeStringToFile(probePath, `local API = require("{requireSpecifier}")\nreturn API\n`)

		local annotatedEntry =
			runLuauLspAnnotate(resolvedRepoDir, probePath, luaurcPath, defsPath, sourcemapPath, settingsPath, platform)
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
						resolvedRepoDir,
						batchProbePath,
						luaurcPath,
						defsPath,
						sourcemapPath,
						settingsPath,
						platform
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
				local shadowLuaurcPath = writeTempLuaurc(
					path.format(path.join(tmpDir, `typeof_shadow_{shadowCounter}.luaurc`)),
					resolvedRepoDir,
					getAliasesForFile(modulePath)
				)
				fs.writeStringToFile(
					shadowPath,
					prepareShadowSource(source, modulePath, resolvedRepoDir, PROBE_REPO_ALIAS)
				)

				local annotatedShadow = runLuauLspAnnotate(
					resolvedRepoDir,
					shadowPath,
					shadowLuaurcPath,
					defsPath,
					sourcemapPath,
					settingsPath,
					platform
				)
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
				return resolveSpecifier(specifier, fromPath, getAliasesForFile(fromPath))
			end,
			resolveTypeof = resolveTypeof,
		}

		local exportedTypes, typeWarnings = extractTypesFromSource(entryFullPath, sourceLookup)
		local extractedDocs = extractDocsFromSource(entryFullPath, sourceLookup)

		local repoPrefix = `{resolvedRepoDir}/`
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
			valueExport.declaration = formatDeclaration(ExportKind.Value, name, valueExport.type)
			local valueDoc = extractedDocs.values[name]
			if valueDoc then
				valueExport.doc = valueDoc.doc
				valueExport.location = normalizeLocation(valueDoc.location)
				valueExport.category = valueDoc.category
			end
		end

		for name, typeExport in exportedTypes do
			typeExport.declaration = formatDeclaration(ExportKind.Type, name, typeExport.type, typeExport.generics)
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
			categoryOrder = extractedDocs.categoryOrder,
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
