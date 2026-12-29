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

local function readProjectAliases(repoDir: string): { [string]: string }
	local aliases: { [string]: string } = {}
	readAliasesFromDir(repoDir, aliases)

	local srcDir = path.format(path.join(repoDir, "src"))
	if fs.exists(srcDir) then
		readAliasesFromDir(srcDir, aliases)
	end

	if not aliases.repo then
		aliases.repo = repoDir
	end
	if not aliases.root then
		aliases.root = if fs.exists(srcDir) then srcDir else repoDir
	end

	local pkgDir = path.format(path.join(repoDir, "Packages"))
	if not aliases.pkg and fs.exists(pkgDir) then
		aliases.pkg = pkgDir
	end

	local lpmDir = path.format(path.join(repoDir, ".lpm"))
	if not aliases.lpm and fs.exists(lpmDir) then
		aliases.lpm = lpmDir
	end

	return aliases
end

return readProjectAliases
