local fs = require("@std/fs")
local json = require("@std/json")
local parser = require("@std/syntax/parser")
local path = require("@std/path")
local process = require("@std/process")
local syntaxTypes = require("@std/syntax/types")

local function expandAliasPath(baseDir: string, target: string): string
	if target == "~" then
		return path.format(process.homedir())
	end
	if target:sub(1, 2) == "~/" then
		return path.format(path.join(process.homedir(), target:sub(3)))
	end
	if path.isAbsolute(target) then
		return path.format(path.normalize(target))
	end
	return path.format(path.normalize(path.join(baseDir, target)))
end

local function findTableField(tableExpr: syntaxTypes.CstExprTable, fieldName: string): syntaxTypes.CstExpr?
	for _, entry in tableExpr.entries do
		if entry.kind == "record" and entry.key.text == fieldName then
			return entry.value
		elseif entry.kind == "general" and entry.key.tag == "string" then
			local key = (entry.key :: syntaxTypes.CstExprConstantString).value.text
			if key == fieldName then
				return entry.value
			end
		end
	end
	return nil
end

local function parseConfigLuauAliases(source: string): { [string]: string }
	local result: { [string]: string } = {}
	local ok, parsed = pcall(parser.parse, source)
	if not ok then
		return result
	end

	local returnTable: syntaxTypes.CstExprTable? = nil
	for _, stmt in parsed.root.statements do
		if stmt.tag == "return" then
			local firstExpr = stmt.expressions[1]
			if firstExpr and firstExpr.tag == "table" then
				returnTable = firstExpr :: syntaxTypes.CstExprTable
			end
			break
		end
	end
	if not returnTable then
		return result
	end

	local luauExpr = findTableField(returnTable, "luau")
	if not luauExpr or luauExpr.tag ~= "table" then
		return result
	end

	local aliasesExpr = findTableField(luauExpr :: syntaxTypes.CstExprTable, "aliases")
	if not aliasesExpr or aliasesExpr.tag ~= "table" then
		return result
	end

	for _, entry in (aliasesExpr :: syntaxTypes.CstExprTable).entries do
		if entry.value.tag ~= "string" then
			continue
		end
		local value = (entry.value :: syntaxTypes.CstExprConstantString).value.text
		if entry.kind == "record" then
			result[entry.key.text] = value
		elseif entry.kind == "general" and entry.key.tag == "string" then
			local key = (entry.key :: syntaxTypes.CstExprConstantString).value.text
			result[key] = value
		end
	end

	return result
end

local function parseLuaurcAliases(source: string): { [string]: string }
	local result: { [string]: string } = {}
	local ok, decoded = pcall(json.deserialize, source)
	if not ok or typeof(decoded) ~= "table" then
		return result
	end

	local aliases = (decoded :: { aliases: unknown }).aliases
	if typeof(aliases) ~= "table" then
		return result
	end

	for key, value in aliases :: { [unknown]: unknown } do
		if typeof(key) == "string" and typeof(value) == "string" then
			result[key] = value
		end
	end

	return result
end

local function readAliasesFromDir(dir: string, aliases: { [string]: string })
	local luaurcPath = path.format(path.join(dir, ".luaurc"))
	if fs.exists(luaurcPath) then
		for key, value in parseLuaurcAliases(fs.readFileToString(luaurcPath)) do
			aliases[key] = expandAliasPath(dir, value)
		end
	end

	local configPath = path.format(path.join(dir, ".config.luau"))
	if fs.exists(configPath) then
		for key, value in parseConfigLuauAliases(fs.readFileToString(configPath)) do
			aliases[key] = expandAliasPath(dir, value)
		end
	end
end

local function collectAncestorDirs(rootDir: string, startDir: string): { string }
	local normalizedRoot = path.format(path.normalize(rootDir))
	local current = path.format(path.normalize(startDir))
	local chain: { string } = {}

	while true do
		table.insert(chain, 1, current)
		if current == normalizedRoot then
			break
		end
		local parent = path.format(path.dirname(current))
		if parent == current then
			break
		end
		current = parent
	end

	if chain[1] ~= normalizedRoot then
		table.insert(chain, 1, normalizedRoot)
	end

	return chain
end

local function readProjectAliases(repoDir: string, fromPath: string?): { [string]: string }
	local aliases: { [string]: string } = {}
	local targetDir = repoDir

	if fromPath then
		local resolvedTarget = if path.isAbsolute(fromPath)
			then path.format(path.normalize(fromPath))
			else path.format(path.normalize(path.join(repoDir, fromPath)))
		targetDir = if fs.exists(resolvedTarget) and fs.type(resolvedTarget) == "dir"
			then resolvedTarget
			else path.format(path.dirname(resolvedTarget))
	else
		local srcDir = path.format(path.join(repoDir, "src"))
		if fs.exists(srcDir) then
			targetDir = srcDir
		end
	end

	for _, dir in collectAncestorDirs(repoDir, targetDir) do
		if fs.exists(dir) then
			readAliasesFromDir(dir, aliases)
		end
	end

	return aliases
end

return readProjectAliases
