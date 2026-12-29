local canonicalizeGenerics = require("./canonicalizeGenerics")
local substituteGenerics = require("./substituteGenerics")
local types = require("@root/types")

--[[
	Expands a generic or non-generic exported type alias for comparison at a given
	surrounding generic depth so inner generics never collide with outer ones.
]]
local function instantiateTypeExport(
	typeExport: types.TypeExport,
	typeArguments: { types.TypeExpr }?,
	initialDepth: number
): types.TypeExpr
	if #typeExport.generics == 0 then
		local canonical = canonicalizeGenerics(typeExport.type, nil, initialDepth)
		return canonical
	end

	local bindings: { [string]: types.TypeExpr } = {}
	for index, generic in typeExport.generics do
		local bound = if typeArguments then typeArguments[index] else nil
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
