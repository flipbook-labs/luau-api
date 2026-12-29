local canonicalizeGenerics = require("./canonicalizeGenerics")
local substituteGenerics = require("./substituteGenerics")
local types = require("@root/types")

--[[
	Expands a referenced public type alias with its type arguments, then
	normalizes any inner function generics starting from `initialDepth` so
	expanded aliases match the surrounding generic numbering without colliding
	with outer generic parameters.
]]
local function instantiateTypeExport(
	typeExport: types.TypeExport,
	arguments: { types.TypeExpr }?,
	initialDepth: number?
): types.TypeExpr
	if #typeExport.generics == 0 then
		local canonical = canonicalizeGenerics(typeExport.type, nil, initialDepth)
		return canonical
	end

	local args = arguments or {}
	local bindings: { [string]: types.TypeExpr } = {}
	for index, generic in typeExport.generics do
		if generic.isPack then
			continue
		end
		local bound = args[index]
		if not bound and generic.default then
			bound = substituteGenerics(generic.default, bindings)
		end
		if bound then
			bindings[generic.name] = bound
		end
	end

	local expanded = if next(bindings) == nil then typeExport.type else substituteGenerics(typeExport.type, bindings)
	local canonical = canonicalizeGenerics(expanded, nil, initialDepth)
	return canonical
end

return instantiateTypeExport
