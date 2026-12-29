local parser = require("@std/syntax/parser")
local path = require("@std/path")
local printer = require("@std/syntax/printer")
local syntaxTypes = require("@std/syntax/types")
local visitor = require("@std/syntax/visitor")

local function resolveRelativeBase(modulePath: string, specifier: string): (string?, string?)
	local moduleDir = path.dirname(modulePath)
	local fileName = path.basename(modulePath)
	local isInit = fileName == "init.luau"

	if specifier:sub(1, 6) == "@self/" then
		local stem = (fileName or ""):gsub("%.luau$", "")
		local baseDir = if isInit then path.format(moduleDir) else path.format(path.join(moduleDir, stem))
		return baseDir, specifier:sub(7)
	elseif specifier:sub(1, 2) == "./" or specifier:sub(1, 3) == "../" then
		local baseDir = if isInit then path.format(path.dirname(moduleDir)) else path.format(moduleDir)
		return baseDir, specifier
	end

	return nil, nil
end

local function rewriteRequireSpecifier(
	specifier: string,
	modulePath: string,
	repoDir: string,
	probeRepoAlias: string
): string
	local baseDir, rest = resolveRelativeBase(modulePath, specifier)
	if not baseDir or not rest then
		return specifier
	end

	local resolved = path.format(path.normalize(path.join(baseDir, rest)))
	local repoPrefix = `{repoDir}/`
	if resolved:sub(1, #repoPrefix) == repoPrefix then
		return `@{probeRepoAlias}/{resolved:sub(#repoPrefix + 1)}`
	end
	if resolved == repoDir then
		return `@{probeRepoAlias}/init`
	end
	return specifier
end

local function formatQuotedString(expr: syntaxTypes.CstExprConstantString, value: string): string
	if expr.quoteStyle == "single" then
		return `'{value}'`
	elseif expr.quoteStyle == "block" then
		local equals = string.rep("=", expr.blockDepth)
		return `[{equals}[{value}]{equals}]`
	elseif expr.quoteStyle == "interp" then
		return "`" .. value .. "`"
	end
	return `"{value}"`
end

--[[
	Prepares a module copy for `luau-lsp --annotate` typeof resolution:
	1. Strips `export type X = typeof(...)` so luau-lsp prints the local's full
	   structural type instead of collapsing it behind the alias name.
	2. Rewrites `./`, `../`, and `@self/` string arguments in parsed `require`
	   calls to the temporary repo alias without modifying string literals or
	   string singleton types elsewhere in the file.
]]
local function prepareShadowSource(source: string, modulePath: string, repoDir: string, probeRepoAlias: string): string
	local ok, parsed = pcall(parser.parse, source)
	if not ok then
		return source
	end

	local replacements: syntaxTypes.Replacements = {}
	local hasReplacements = false

	local cstVisitor = visitor.create()
	cstVisitor.visitStatTypeAlias = function(node: syntaxTypes.CstStatTypeAlias): boolean
		if node.isExported and node.type.tag == "typeof" then
			replacements[node] = ""
			hasReplacements = true
			return false
		end
		return true
	end
	cstVisitor.visitExprCall = function(node: syntaxTypes.CstExprCall): boolean
		if
			node.func.tag == "global"
			and node.func.name.text == "require"
			and #node.arguments == 1
			and node.arguments[1].tag == "string"
		then
			local arg = node.arguments[1] :: syntaxTypes.CstExprConstantString
			local rewritten = rewriteRequireSpecifier(arg.value.text, modulePath, repoDir, probeRepoAlias)
			if rewritten ~= arg.value.text then
				replacements[arg] = formatQuotedString(arg, rewritten)
				hasReplacements = true
			end
		end
		return true
	end

	visitor.visitBlock(parsed.root, cstVisitor)
	if not hasReplacements then
		return source
	end

	return printer.printFile(parsed, replacements)
end

return prepareShadowSource
