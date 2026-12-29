local substituteGenerics = require("./substituteGenerics")
local types = require("@root/types")

local function instantiateTypeExport(typeExport: types.TypeExport, arguments: { types.TypeExpr }?): types.TypeExpr
	if #typeExport.generics == 0 then
		return typeExport.type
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

	if next(bindings) == nil then
		return typeExport.type
	end

	return substituteGenerics(typeExport.type, bindings)
end

return instantiateTypeExport
