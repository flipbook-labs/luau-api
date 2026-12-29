local ExportKind = require("@root/enums/ExportKind")
local TypePackTag = require("@root/enums/TypePackTag")
local TypeTag = require("@root/enums/TypeTag")
local formatGenerics = require("./formatGenerics")
local formatType = require("./formatType")
local types = require("@root/types")

-- When a declaration is longer than this and its type is a function, table, or
-- union, it splits over several lines to avoid sideways scrolling in code blocks.
local MAX_LINE_LENGTH = 80

local function formatTypePack(pack: types.TypePackExpr, isReturn: boolean): string
	if pack.tag == TypePackTag.Variadic then
		local inner = if pack.type then formatType(pack.type) else "unknown"
		return `...{inner}`
	end
	if pack.tag == TypePackTag.Generic then
		return `{pack.displayName or pack.name or "T"}...`
	end

	local parts: { string } = {}
	if pack.types then
		for _, item in pack.types do
			table.insert(parts, formatType(item))
		end
	end
	if pack.tail then
		table.insert(parts, formatTypePack(pack.tail, false))
	end

	if isReturn and #parts == 1 and not pack.tail then
		local onlyType = if pack.types then pack.types[1] else nil
		if onlyType and onlyType.tag ~= TypeTag.Function then
			return parts[1]
		end
	end

	return `({table.concat(parts, ", ")})`
end

local function formatVarargParam(pack: types.TypePackExpr): string
	if pack.tag == TypePackTag.Variadic then
		local inner = if pack.type then formatType(pack.type) else "unknown"
		return `...: {inner}`
	end
	if pack.tag == TypePackTag.Generic then
		return `...: {pack.displayName or pack.name or "T"}...`
	end
	return `...: {formatTypePack(pack, false)}`
end

local function formatFunctionDeclaration(name: string, exportedType: types.TypeExpr): string
	local genericsText = formatGenerics(exportedType.generics, formatType)
	local params: { string } = {}

	if exportedType.params then
		local usedNames: { [string]: boolean } = {}
		for _, param in exportedType.params do
			if param.name then
				usedNames[param.name] = true
			end
		end

		local nextArg = 1
		for _, param in exportedType.params do
			local label = param.name
			if not label then
				while usedNames[`arg{nextArg}`] do
					nextArg += 1
				end
				local generated = `arg{nextArg}`
				usedNames[generated] = true
				nextArg += 1
				label = generated
			end
			table.insert(params, `{label}: {formatType(param.type)}`)
		end
	end
	if exportedType.vararg then
		table.insert(params, formatVarargParam(exportedType.vararg))
	end

	local returnText = if exportedType.returns then formatTypePack(exportedType.returns, true) else "()"
	local singleLine = `function {name}{genericsText}({table.concat(params, ", ")}): {returnText}`
	if #singleLine <= MAX_LINE_LENGTH or #params <= 1 then
		return singleLine
	end

	return `function {name}{genericsText}(\n\t{table.concat(params, ",\n\t")}\n): {returnText}`
end

local function isValidIdentifier(name: string): boolean
	return name:match("^[%a_][%w_]*$") ~= nil
end

local function formatValueKey(name: string): string
	if isValidIdentifier(name) then
		return name
	end
	return `[{string.format("%q", name)}]`
end

--[[
	Writes a whole export as Luau. Types render as `export type Name<T> = ...`,
	functions with valid identifier names render as `function name(...): ...`,
	and other values render as `name: Type` (or `["key"]: Type`).
]]
local function formatDeclaration(
	exportKind: types.ExportKind,
	name: string,
	exportedType: types.TypeExpr,
	generics: { types.GenericParam }?
): string
	if exportKind == ExportKind.Value and exportedType.tag == TypeTag.Function and isValidIdentifier(name) then
		return formatFunctionDeclaration(name, exportedType)
	end

	local prefix = if exportKind == ExportKind.Type
		then `export type {name}{formatGenerics(generics, formatType)} =`
		else `{formatValueKey(name)}:`

	local line = `{prefix} {formatType(exportedType)}`
	if #line <= MAX_LINE_LENGTH then
		return line
	end

	local isUnion = exportedType.tag == TypeTag.Union
	return `{prefix}{if isUnion then "" else " "}{formatType(exportedType, true)}`
end

return formatDeclaration
