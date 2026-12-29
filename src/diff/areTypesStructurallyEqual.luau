local TypePackTag = require("@root/enums/TypePackTag")
local TypeTag = require("@root/enums/TypeTag")
local canonicalizeGenerics = require("./canonicalizeGenerics")
local formatTypeKey = require("@root/format/formatTypeKey")
local substituteGenerics = require("./substituteGenerics")
local types = require("@root/types")

export type TypeContext = {
	beforeTypes: { [string]: types.TypeExport },
	afterTypes: { [string]: types.TypeExport },
}

type CompareState = {
	visited: { [string]: boolean },
	genericDepth: number,
}

local areExprsEqual: (before: types.TypeExpr, after: types.TypeExpr, typeContext: TypeContext, state: CompareState) -> boolean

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

local function unwrapPack(pack: types.TypePackExpr?): types.TypePackExpr?
	if pack and pack.tag == TypePackTag.Explicit and (not pack.types or #pack.types == 0) then
		return unwrapPack(pack.tail)
	end
	return pack
end

local function arePacksEqual(
	beforePack: types.TypePackExpr?,
	afterPack: types.TypePackExpr?,
	typeContext: TypeContext,
	state: CompareState
): boolean
	local before = unwrapPack(beforePack)
	local after = unwrapPack(afterPack)
	if not before and not after then
		return true
	end
	if not before or not after or before.tag ~= after.tag then
		return false
	end

	if before.tag == TypePackTag.Explicit then
		local beforeItems = before.types or {}
		local afterItems = after.types or {}
		if #beforeItems ~= #afterItems then
			return false
		end
		for index = 1, #beforeItems do
			if not areExprsEqual(beforeItems[index], afterItems[index], typeContext, state) then
				return false
			end
		end
		return arePacksEqual(before.tail, after.tail, typeContext, state)
	elseif before.tag == TypePackTag.Variadic then
		if not before.type or not after.type then
			return before.type == after.type
		end
		return areExprsEqual(before.type, after.type, typeContext, state)
	end

	return before.name == after.name
end

local function collectCompositeMembers(
	expr: types.TypeExpr,
	tag: types.TypeTag,
	knownTypes: { [string]: types.TypeExport },
	depth: number,
	seenRefs: { [string]: boolean },
	out: { types.TypeExpr }
)
	if expr.tag == tag and expr.members then
		for _, member in expr.members do
			collectCompositeMembers(member, tag, knownTypes, depth, seenRefs, out)
		end
		return
	end
	if expr.tag == TypeTag.Reference and not expr.prefix and expr.name then
		local alias = knownTypes[expr.name]
		if alias then
			local key = formatTypeKey(expr)
			if not seenRefs[key] then
				local nextSeen = table.clone(seenRefs)
				nextSeen[key] = true
				local expanded = instantiateTypeExport(alias, expr.parameters, depth)
				if expanded.tag == tag then
					collectCompositeMembers(expanded, tag, knownTypes, depth, nextSeen, out)
					return
				end
			end
		end
	end
	table.insert(out, expr)
end

local function areCompositeSetsEqual(
	before: types.TypeExpr,
	after: types.TypeExpr,
	tag: types.TypeTag,
	typeContext: TypeContext,
	state: CompareState
): boolean
	local beforeMembers: { types.TypeExpr } = {}
	local afterMembers: { types.TypeExpr } = {}
	collectCompositeMembers(before, tag, typeContext.beforeTypes, state.genericDepth, {}, beforeMembers)
	collectCompositeMembers(after, tag, typeContext.afterTypes, state.genericDepth, {}, afterMembers)

	for _, beforeMember in beforeMembers do
		local isMatched = false
		for _, afterMember in afterMembers do
			if areExprsEqual(beforeMember, afterMember, typeContext, state) then
				isMatched = true
				break
			end
		end
		if not isMatched then
			return false
		end
	end

	for _, afterMember in afterMembers do
		local isMatched = false
		for _, beforeMember in beforeMembers do
			if areExprsEqual(beforeMember, afterMember, typeContext, state) then
				isMatched = true
				break
			end
		end
		if not isMatched then
			return false
		end
	end

	return true
end

local function areTablesEqual(
	before: types.TypeExpr,
	after: types.TypeExpr,
	typeContext: TypeContext,
	state: CompareState
): boolean
	local beforeProps = before.properties or {}
	local afterProps = after.properties or {}

	for key, oldProp in beforeProps do
		local newProp = afterProps[key]
		if not newProp or oldProp.access ~= newProp.access then
			return false
		end
		if not areExprsEqual(oldProp.type, newProp.type, typeContext, state) then
			return false
		end
	end
	for key in afterProps do
		if not beforeProps[key] then
			return false
		end
	end

	if (before.indexer == nil) ~= (after.indexer == nil) then
		return false
	end
	if before.indexer and after.indexer then
		if before.indexer.access ~= after.indexer.access then
			return false
		end
		if not areExprsEqual(before.indexer.key, after.indexer.key, typeContext, state) then
			return false
		end
		if not areExprsEqual(before.indexer.value, after.indexer.value, typeContext, state) then
			return false
		end
	end

	return true
end

local function areFunctionsEqual(
	before: types.TypeExpr,
	after: types.TypeExpr,
	typeContext: TypeContext,
	state: CompareState
): boolean
	local beforeGenerics = before.generics or {}
	local afterGenerics = after.generics or {}
	if #beforeGenerics ~= #afterGenerics then
		return false
	end
	for index = 1, #beforeGenerics do
		local oldGeneric = beforeGenerics[index]
		local newGeneric = afterGenerics[index]
		if oldGeneric.isPack ~= newGeneric.isPack then
			return false
		end
		if (oldGeneric.default == nil) ~= (newGeneric.default == nil) then
			return false
		end
		if oldGeneric.default and newGeneric.default then
			if not areExprsEqual(oldGeneric.default, newGeneric.default, typeContext, state) then
				return false
			end
		end
	end

	local innerState = state
	if #beforeGenerics > 0 then
		innerState = {
			visited = state.visited,
			genericDepth = state.genericDepth + 1,
		}
	end

	local beforeParams = before.params or {}
	local afterParams = after.params or {}
	if #beforeParams ~= #afterParams then
		return false
	end
	for index = 1, #beforeParams do
		if not areExprsEqual(beforeParams[index].type, afterParams[index].type, typeContext, innerState) then
			return false
		end
	end

	if not arePacksEqual(before.vararg, after.vararg, typeContext, innerState) then
		return false
	end
	return arePacksEqual(before.returns, after.returns, typeContext, innerState)
end

local function expandDifferentAlias(
	before: types.TypeExpr,
	after: types.TypeExpr,
	visitKey: string,
	typeContext: TypeContext,
	state: CompareState
): (types.TypeExpr?, types.TypeExpr?, CompareState?)
	local beforeAlias = if before.tag == TypeTag.Reference
			and not before.prefix
			and before.name
		then typeContext.beforeTypes[before.name]
		else nil
	local afterAlias = if after.tag == TypeTag.Reference
			and not after.prefix
			and after.name
		then typeContext.afterTypes[after.name]
		else nil

	if not beforeAlias and not afterAlias then
		return nil, nil, nil
	end

	local nextBefore = if beforeAlias
		then instantiateTypeExport(beforeAlias, before.parameters, state.genericDepth)
		else before
	local nextAfter = if afterAlias
		then instantiateTypeExport(afterAlias, after.parameters, state.genericDepth)
		else after

	local nextVisited = table.clone(state.visited)
	nextVisited[visitKey] = true
	return nextBefore, nextAfter, {
		visited = nextVisited,
		genericDepth = state.genericDepth,
	}
end

areExprsEqual = function(
	before: types.TypeExpr,
	after: types.TypeExpr,
	typeContext: TypeContext,
	state: CompareState
): boolean
	local beforeKey = formatTypeKey(before)
	local afterKey = formatTypeKey(after)
	if beforeKey == afterKey then
		return true
	end

	local visitKey = `{beforeKey}\0{afterKey}`
	if state.visited[visitKey] then
		return true
	end

	local nextBefore, nextAfter, nextState = expandDifferentAlias(before, after, visitKey, typeContext, state)
	if nextBefore and nextAfter and nextState then
		return areExprsEqual(nextBefore, nextAfter, typeContext, nextState)
	end

	if before.tag == TypeTag.Union or after.tag == TypeTag.Union then
		return areCompositeSetsEqual(before, after, TypeTag.Union, typeContext, state)
	end
	if before.tag == TypeTag.Intersection or after.tag == TypeTag.Intersection then
		return areCompositeSetsEqual(before, after, TypeTag.Intersection, typeContext, state)
	end

	if before.tag ~= after.tag then
		return false
	end

	if before.tag == TypeTag.Optional then
		if not before.inner or not after.inner then
			return before.inner == after.inner
		end
		return areExprsEqual(before.inner, after.inner, typeContext, state)
	elseif before.tag == TypeTag.Array then
		if before.access ~= after.access or not before.inner or not after.inner then
			return false
		end
		return areExprsEqual(before.inner, after.inner, typeContext, state)
	elseif before.tag == TypeTag.Reference then
		if before.prefix ~= after.prefix or before.name ~= after.name then
			return false
		end
		local beforeParams = before.parameters or {}
		local afterParams = after.parameters or {}
		if #beforeParams ~= #afterParams then
			return false
		end
		for index = 1, #beforeParams do
			if not areExprsEqual(beforeParams[index], afterParams[index], typeContext, state) then
				return false
			end
		end
		return true
	elseif before.tag == TypeTag.Table then
		return areTablesEqual(before, after, typeContext, state)
	elseif before.tag == TypeTag.Function then
		return areFunctionsEqual(before, after, typeContext, state)
	end

	return false
end

--[[
	Checks whether two type expressions are structurally identical after resolving
	differently named public type aliases. Identical reference names short-circuit
	without expanding so changes inside a named type stay on that type alone.
]]
local function areTypesStructurallyEqual(
	before: types.TypeExpr,
	after: types.TypeExpr,
	typeContext: TypeContext
): boolean
	return areExprsEqual(before, after, typeContext, {
		visited = {},
		genericDepth = 0,
	})
end

return areTypesStructurallyEqual
