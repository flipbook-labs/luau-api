local ChangeKind = require("@root/enums/ChangeKind")
local Severity = require("@root/enums/Severity")
local TypePackTag = require("@root/enums/TypePackTag")
local TypeTag = require("@root/enums/TypeTag")
local Variance = require("@root/enums/Variance")
local formatType = require("@root/format/formatType")
local formatTypeKey = require("@root/format/formatTypeKey")
local instantiateTypeExport = require("./instantiateTypeExport")
local types = require("@root/types")

export type TypeContext = {
	beforeTypes: { [string]: types.TypeExport },
	afterTypes: { [string]: types.TypeExport },
}

type TraversalState = {
	visited: { [string]: boolean },
	genericDepth: number,
}

local diffTypeExprs: (
	before: types.TypeExpr,
	after: types.TypeExpr,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
) -> ()

local packReferencesKnownType: (pack: types.TypePackExpr?, knownTypes: { [string]: types.TypeExport }) -> boolean

local function referencesKnownType(expr: types.TypeExpr?, knownTypes: { [string]: types.TypeExport }): boolean
	if not expr then
		return false
	end
	if expr.tag == TypeTag.Reference then
		if not expr.prefix and expr.name and knownTypes[expr.name] then
			return true
		end
		if expr.parameters then
			for _, parameter in expr.parameters do
				if referencesKnownType(parameter, knownTypes) then
					return true
				end
			end
		end
		return false
	elseif expr.tag == TypeTag.Optional or expr.tag == TypeTag.Array then
		return referencesKnownType(expr.inner, knownTypes)
	elseif expr.tag == TypeTag.Union or expr.tag == TypeTag.Intersection then
		if expr.members then
			for _, member in expr.members do
				if referencesKnownType(member, knownTypes) then
					return true
				end
			end
		end
		return false
	elseif expr.tag == TypeTag.Table then
		if expr.properties then
			for _, prop in expr.properties do
				if referencesKnownType(prop.type, knownTypes) then
					return true
				end
			end
		end
		if expr.indexer then
			if
				referencesKnownType(expr.indexer.key, knownTypes)
				or referencesKnownType(expr.indexer.value, knownTypes)
			then
				return true
			end
		end
		return false
	elseif expr.tag == TypeTag.Function then
		if expr.params then
			for _, param in expr.params do
				if referencesKnownType(param.type, knownTypes) then
					return true
				end
			end
		end
		if packReferencesKnownType(expr.vararg, knownTypes) or packReferencesKnownType(expr.returns, knownTypes) then
			return true
		end
		return false
	end
	return false
end

packReferencesKnownType = function(pack: types.TypePackExpr?, knownTypes: { [string]: types.TypeExport }): boolean
	if not pack then
		return false
	end
	if pack.tag == TypePackTag.Variadic then
		return referencesKnownType(pack.type, knownTypes)
	elseif pack.tag == TypePackTag.Explicit then
		if pack.types then
			for _, item in pack.types do
				if referencesKnownType(item, knownTypes) then
					return true
				end
			end
		end
		return packReferencesKnownType(pack.tail, knownTypes)
	end
	return false
end

local function isOptionalExpr(expr: types.TypeExpr): boolean
	return expr.tag == TypeTag.Optional
end

local function unwrapOptional(expr: types.TypeExpr): types.TypeExpr
	if expr.tag == TypeTag.Optional and expr.inner then
		return expr.inner
	end
	return expr
end

local function asOptional(expr: types.TypeExpr): types.TypeExpr
	if isOptionalExpr(expr) then
		return expr
	end
	return {
		tag = TypeTag.Optional,
		inner = expr,
	}
end

local function getUnionMemberSet(expr: types.TypeExpr): { [string]: types.TypeExpr }
	local set: { [string]: types.TypeExpr } = {}
	if expr.tag == TypeTag.Union and expr.members then
		for _, member in expr.members do
			set[formatTypeKey(member)] = member
		end
	else
		set[formatTypeKey(expr)] = expr
	end
	return set
end

local function pushChange(
	changes: { types.ApiChange },
	exportKind: types.ExportKind,
	changeKind: types.ChangeKind,
	severity: types.Severity,
	path: string,
	message: string,
	before: string?,
	after: string?
)
	table.insert(changes, {
		exportKind = exportKind,
		changeKind = changeKind,
		severity = severity,
		path = path,
		message = message,
		before = before,
		after = after,
	})
end

local function getSortedKeys<T>(map: { [string]: T }?): { string }
	local keys: { string } = {}
	if map then
		for key in map do
			table.insert(keys, key)
		end
		table.sort(keys)
	end
	return keys
end

local function diffGenerics(
	beforeGenerics: { types.GenericParam }?,
	afterGenerics: { types.GenericParam }?,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange }
)
	local beforeList = beforeGenerics or {}
	local afterList = afterGenerics or {}

	if #afterList < #beforeList then
		pushChange(
			changes,
			exportKind,
			ChangeKind.Modified,
			Severity.Breaking,
			`{path}<>`,
			`Removed generic parameter ({#beforeList} -> {#afterList})`,
			nil,
			nil
		)
		return
	end

	-- A caller that leaves a parameter out gets its default, so removing or changing
	-- the default breaks that caller.
	for index, oldParam in beforeList do
		local newParam = afterList[index]
		local oldKey = if oldParam.default then formatTypeKey(oldParam.default) else nil
		local newKey = if newParam.default then formatTypeKey(newParam.default) else nil
		local oldDefault = if oldParam.default then formatType(oldParam.default) else nil
		local newDefault = if newParam.default then formatType(newParam.default) else nil
		local genericPath = `{path}<{newParam.displayName or newParam.name}>`
		if oldKey == newKey then
			continue
		elseif not newDefault then
			pushChange(
				changes,
				exportKind,
				ChangeKind.Removed,
				Severity.Breaking,
				genericPath,
				"Removed default",
				oldDefault,
				nil
			)
		elseif not oldDefault then
			pushChange(
				changes,
				exportKind,
				ChangeKind.Added,
				Severity.Additive,
				genericPath,
				"Added default",
				nil,
				newDefault
			)
		else
			pushChange(
				changes,
				exportKind,
				ChangeKind.Modified,
				Severity.Breaking,
				genericPath,
				"Changed default",
				oldDefault,
				newDefault
			)
		end
	end

	for index = #beforeList + 1, #afterList do
		local added = afterList[index]
		local severity = if added.default then Severity.Additive else Severity.Breaking
		local message = if added.default
			then `Added defaulted generic parameter "{added.displayName or added.name}"`
			else `Added required generic parameter "{added.displayName or added.name}"`
		pushChange(
			changes,
			exportKind,
			ChangeKind.Added,
			severity,
			`{path}<{added.displayName or added.name}>`,
			message,
			nil,
			nil
		)
	end
end

local function classifyAccessChange(
	beforeAccess: string?,
	afterAccess: string?,
	variance: types.Variance
): types.Severity
	if variance == Variance.Contravariant then
		return if beforeAccess == nil and afterAccess ~= nil then Severity.NonBreaking else Severity.Breaking
	end
	return if afterAccess == nil then Severity.NonBreaking else Severity.Breaking
end

local function diffTables(
	before: types.TypeExpr,
	after: types.TypeExpr,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
)
	local beforeProps = before.properties or {}
	local afterProps = after.properties or {}

	for _, key in getSortedKeys(beforeProps) do
		local oldProp: types.TableProperty = beforeProps[key]
		local newProp: types.TableProperty? = afterProps[key]
		local propPath = `{path}.{key}`
		if not newProp then
			pushChange(
				changes,
				exportKind,
				ChangeKind.Removed,
				Severity.Breaking,
				propPath,
				`Removed property "{key}"`,
				formatType(oldProp.type),
				nil
			)
		else
			if oldProp.access ~= newProp.access then
				local severity = classifyAccessChange(oldProp.access, newProp.access, variance)
				pushChange(
					changes,
					exportKind,
					ChangeKind.Modified,
					severity,
					propPath,
					`Changed property access from "{oldProp.access or "read/write"}" to "{newProp.access or "read/write"}"`,
					formatType(oldProp.type),
					formatType(newProp.type)
				)
			end
			-- Unannotated table properties follow the surrounding variance rather
			-- than strict Luau invariance so narrowing a field on a returned table
			-- without `read` annotations does not cause noisy breaking reports.
			diffTypeExprs(oldProp.type, newProp.type, variance, exportKind, propPath, changes, typeContext, state)
		end
	end

	for _, key in getSortedKeys(afterProps) do
		if not beforeProps[key] then
			local newProp = afterProps[key]
			local propPath = `{path}.{key}`
			local isOptional = isOptionalExpr(newProp.type)
			local severity = if isOptional or variance == Variance.Covariant
				then Severity.Additive
				else Severity.Breaking
			local message = if isOptional then `Added optional property "{key}"` else `Added required property "{key}"`
			pushChange(
				changes,
				exportKind,
				ChangeKind.Added,
				severity,
				propPath,
				message,
				nil,
				formatType(newProp.type)
			)
		end
	end

	if before.indexer and not after.indexer then
		pushChange(
			changes,
			exportKind,
			ChangeKind.Removed,
			Severity.Breaking,
			`{path}[]`,
			"Removed table indexer",
			`[{formatType(before.indexer.key)}]: {formatType(before.indexer.value)}`,
			nil
		)
	elseif not before.indexer and after.indexer then
		local severity = if variance == Variance.Contravariant then Severity.Additive else Severity.Breaking
		pushChange(
			changes,
			exportKind,
			ChangeKind.Added,
			severity,
			`{path}[]`,
			"Added table indexer",
			nil,
			`[{formatType(after.indexer.key)}]: {formatType(after.indexer.value)}`
		)
	elseif before.indexer and after.indexer then
		if before.indexer.access ~= after.indexer.access then
			local severity = classifyAccessChange(before.indexer.access, after.indexer.access, variance)
			pushChange(
				changes,
				exportKind,
				ChangeKind.Modified,
				severity,
				`{path}[]`,
				`Changed indexer access from "{before.indexer.access or "read/write"}" to "{after.indexer.access or "read/write"}"`,
				formatType(before),
				formatType(after)
			)
		end
		diffTypeExprs(
			before.indexer.key,
			after.indexer.key,
			Variance.Invariant,
			exportKind,
			`{path}[key]`,
			changes,
			typeContext,
			state
		)
		diffTypeExprs(
			before.indexer.value,
			after.indexer.value,
			variance,
			exportKind,
			`{path}[]`,
			changes,
			typeContext,
			state
		)
	end
end

-- The part of a pack that takes any number of values, such as `...string` or a
-- generic pack like `T...`. In a pack that starts with values in fixed
-- positions, such as `(string, ...number)`, this part comes last.
local function getPackTail(pack: types.TypePackExpr?): types.TypePackExpr?
	if pack and pack.tag == TypePackTag.Explicit then
		return pack.tail
	end
	return pack
end

local function formatPackTail(pack: types.TypePackExpr, isKey: boolean?): string
	if pack.tag == TypePackTag.Variadic then
		local format = if isKey then formatTypeKey else formatType
		return `...{if pack.type then format(pack.type) else "unknown"}`
	end
	local name = if isKey then pack.name else pack.displayName or pack.name
	return `{name or "T"}...`
end

local function diffPackTails(
	beforeTail: types.TypePackExpr?,
	afterTail: types.TypePackExpr?,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
)
	if not beforeTail and not afterTail then
		return
	elseif not beforeTail and afterTail then
		pushChange(
			changes,
			exportKind,
			ChangeKind.Added,
			Severity.Additive,
			path,
			"Added variadic values",
			nil,
			formatPackTail(afterTail)
		)
	elseif beforeTail and not afterTail then
		pushChange(
			changes,
			exportKind,
			ChangeKind.Removed,
			Severity.Breaking,
			path,
			"Removed variadic values",
			formatPackTail(beforeTail),
			nil
		)
	elseif beforeTail and afterTail then
		local isBothVariadic = beforeTail.tag == TypePackTag.Variadic and afterTail.tag == TypePackTag.Variadic
		if isBothVariadic and beforeTail.type and afterTail.type then
			diffTypeExprs(beforeTail.type, afterTail.type, variance, exportKind, path, changes, typeContext, state)
		elseif formatPackTail(beforeTail, true) ~= formatPackTail(afterTail, true) then
			pushChange(
				changes,
				exportKind,
				ChangeKind.Modified,
				Severity.Breaking,
				path,
				"Changed variadic values",
				formatPackTail(beforeTail),
				formatPackTail(afterTail)
			)
		end
	end
end

local function diffReturnPacks(
	beforePack: types.TypePackExpr?,
	afterPack: types.TypePackExpr?,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
)
	local beforeTypes = if beforePack
			and beforePack.tag == TypePackTag.Explicit
			and beforePack.types
		then beforePack.types
		else {}
	local afterTypes = if afterPack
			and afterPack.tag == TypePackTag.Explicit
			and afterPack.types
		then afterPack.types
		else {}

	local beforeTail = getPackTail(beforePack)
	local afterTail = getPackTail(afterPack)

	if #afterTypes < #beforeTypes then
		if variance == Variance.Contravariant and afterTail then
			local countBefore = #changes
			for index = #afterTypes + 1, #beforeTypes do
				if afterTail.tag == TypePackTag.Variadic and afterTail.type then
					-- A variadic return pack may yield zero values, so each position
					-- covered by `...T` behaves like `T?`.
					diffTypeExprs(
						beforeTypes[index],
						asOptional(afterTail.type),
						variance,
						exportKind,
						`{path}()#{index}`,
						changes,
						typeContext,
						state
					)
				else
					pushChange(
						changes,
						exportKind,
						ChangeKind.Removed,
						Severity.Breaking,
						`{path}()#{index}`,
						`Removed fixed return value #{index} into {formatPackTail(afterTail)}`,
						formatType(beforeTypes[index]),
						formatPackTail(afterTail)
					)
				end
			end
			if #changes == countBefore then
				pushChange(
					changes,
					exportKind,
					ChangeKind.Removed,
					Severity.NonBreaking,
					`{path}()`,
					`Return value count decreased from {#beforeTypes} to {#afterTypes}`,
					nil,
					nil
				)
			end
		else
			local severity = if variance == Variance.Contravariant then Severity.NonBreaking else Severity.Breaking
			pushChange(
				changes,
				exportKind,
				ChangeKind.Removed,
				severity,
				`{path}()`,
				`Return value count decreased from {#beforeTypes} to {#afterTypes}`,
				nil,
				nil
			)
		end
	end

	local sharedCount = math.min(#beforeTypes, #afterTypes)
	for index = 1, sharedCount do
		local retPath = if sharedCount == 1 then `{path}()` else `{path}()#{index}`
		diffTypeExprs(beforeTypes[index], afterTypes[index], variance, exportKind, retPath, changes, typeContext, state)
	end

	for index = #beforeTypes + 1, #afterTypes do
		local addedType = afterTypes[index]
		local retPath = `{path}()#{index}`
		if beforeTail then
			if beforeTail.tag == TypePackTag.Variadic and beforeTail.type then
				-- A variadic return pack may yield zero values, so each position
				-- previously covered by `...T` behaved like `T?`.
				local previousType = asOptional(beforeTail.type)
				local countBefore = #changes
				diffTypeExprs(previousType, addedType, variance, exportKind, retPath, changes, typeContext, state)
				if #changes == countBefore then
					pushChange(
						changes,
						exportKind,
						ChangeKind.Modified,
						Severity.NonBreaking,
						retPath,
						`Fixed return value #{index} from {formatPackTail(beforeTail)}`,
						formatType(previousType),
						formatType(addedType)
					)
				end
			else
				pushChange(
					changes,
					exportKind,
					ChangeKind.Modified,
					Severity.Breaking,
					retPath,
					`Replaced {formatPackTail(beforeTail)} at return value #{index}`,
					formatPackTail(beforeTail),
					formatType(addedType)
				)
			end
		else
			local severity = if variance == Variance.Contravariant and not isOptionalExpr(addedType)
				then Severity.Breaking
				else Severity.Additive
			pushChange(
				changes,
				exportKind,
				ChangeKind.Added,
				severity,
				retPath,
				`Added return value #{index}`,
				nil,
				formatType(addedType)
			)
		end
	end

	diffPackTails(beforeTail, afterTail, variance, exportKind, `{path}()...`, changes, typeContext, state)
end

local function diffFunctions(
	before: types.TypeExpr,
	after: types.TypeExpr,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
)
	diffGenerics(before.generics, after.generics, exportKind, path, changes)

	local hasGenerics = (before.generics ~= nil and #before.generics > 0)
		or (after.generics ~= nil and #after.generics > 0)
	local innerState: TraversalState? = state
	if hasGenerics then
		innerState = {
			visited = if state then state.visited else {},
			genericDepth = (if state then state.genericDepth else 0) + 1,
		}
	end

	local paramVariance = if variance == Variance.Contravariant then Variance.Covariant else Variance.Contravariant
	local returnVariance = if variance == Variance.Contravariant then Variance.Contravariant else Variance.Covariant

	local beforeParams = before.params or {}
	local afterParams = after.params or {}
	local sharedCount = math.min(#beforeParams, #afterParams)

	for index = 1, sharedCount do
		local oldParam = beforeParams[index]
		local newParam = afterParams[index]
		local label = newParam.name or oldParam.name or `arg{index}`
		diffTypeExprs(
			oldParam.type,
			newParam.type,
			paramVariance,
			exportKind,
			`{path}({label})`,
			changes,
			typeContext,
			innerState
		)
	end

	for index = #beforeParams + 1, #afterParams do
		local added = afterParams[index]
		local label = added.name or `arg{index}`
		local paramPath = `{path}({label})`
		if before.vararg then
			if before.vararg.tag == TypePackTag.Variadic and before.vararg.type then
				-- A variadic tail accepts zero or more values, so each position
				-- previously covered by `...T` behaved like `T?`.
				local previousType = asOptional(before.vararg.type)
				local countBefore = #changes
				diffTypeExprs(
					previousType,
					added.type,
					paramVariance,
					exportKind,
					paramPath,
					changes,
					typeContext,
					innerState
				)
				if #changes == countBefore then
					pushChange(
						changes,
						exportKind,
						ChangeKind.Modified,
						Severity.NonBreaking,
						paramPath,
						`Fixed parameter "{label}" from {formatPackTail(before.vararg)}`,
						formatType(previousType),
						formatType(added.type)
					)
				end
			else
				pushChange(
					changes,
					exportKind,
					ChangeKind.Modified,
					Severity.Breaking,
					paramPath,
					`Replaced {formatPackTail(before.vararg)} at parameter "{label}"`,
					formatPackTail(before.vararg),
					formatType(added.type)
				)
			end
		else
			local isOptional = isOptionalExpr(added.type)
			local severity = if isOptional then Severity.Additive else Severity.Breaking
			local message = if isOptional
				then `Added optional parameter "{label}"`
				else `Added required parameter "{label}"`
			pushChange(changes, exportKind, ChangeKind.Added, severity, paramPath, message, nil, formatType(added.type))
		end
	end

	for index = #afterParams + 1, #beforeParams do
		local removed = beforeParams[index]
		local label = removed.name or `arg{index}`
		pushChange(
			changes,
			exportKind,
			ChangeKind.Removed,
			Severity.Breaking,
			`{path}({label})`,
			`Removed parameter "{label}"`,
			formatType(removed.type),
			nil
		)
	end

	diffPackTails(
		before.vararg,
		after.vararg,
		paramVariance,
		exportKind,
		`{path}(...)`,
		changes,
		typeContext,
		innerState
	)
	diffReturnPacks(before.returns, after.returns, returnVariance, exportKind, path, changes, typeContext, innerState)
end

local function diffUnions(
	before: types.TypeExpr,
	after: types.TypeExpr,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
): boolean
	local beforeSet = getUnionMemberSet(before)
	local afterSet = getUnionMemberSet(after)

	local added: { string } = {}
	local removed: { string } = {}
	local sharedKeys: { string } = {}

	for key, member in afterSet do
		if beforeSet[key] then
			table.insert(sharedKeys, key)
		else
			table.insert(added, formatType(member))
		end
	end
	for key, member in beforeSet do
		if not afterSet[key] then
			table.insert(removed, formatType(member))
		end
	end

	-- Members can come out in another order, such as after an alias's generic
	-- parameters are filled in. The same members in any order are the same union.
	if #added == 0 and #removed == 0 then
		if typeContext then
			table.sort(sharedKeys)
			for _, key in sharedKeys do
				local oldMember = beforeSet[key]
				local newMember = afterSet[key]
				if
					referencesKnownType(oldMember, typeContext.beforeTypes)
					or referencesKnownType(newMember, typeContext.afterTypes)
				then
					diffTypeExprs(oldMember, newMember, variance, exportKind, path, changes, typeContext, state)
				end
			end
		end
		return true
	end

	if #sharedKeys == 0 then
		return false
	end

	table.sort(added)
	table.sort(removed)

	local beforeSig = formatType(before)
	local afterSig = formatType(after)

	if #removed > 0 and #added == 0 then
		local severity = if variance == Variance.Covariant then Severity.NonBreaking else Severity.Breaking
		local message = if variance == Variance.Covariant
			then `Narrowed union by removing {table.concat(removed, ", ")}`
			else `Removed union member(s): {table.concat(removed, ", ")}`
		pushChange(changes, exportKind, ChangeKind.Modified, severity, path, message, beforeSig, afterSig)
		return true
	elseif #added > 0 and #removed == 0 then
		local severity = if variance == Variance.Covariant then Severity.Breaking else Severity.Additive
		local message = if variance == Variance.Covariant
			then `Widened return union with {table.concat(added, ", ")}`
			else `Added union member(s): {table.concat(added, ", ")}`
		pushChange(changes, exportKind, ChangeKind.Modified, severity, path, message, beforeSig, afterSig)
		return true
	end

	pushChange(
		changes,
		exportKind,
		ChangeKind.Modified,
		Severity.Breaking,
		path,
		`Changed union members (removed {table.concat(removed, ", ")}; added {table.concat(added, ", ")})`,
		beforeSig,
		afterSig
	)
	return true
end

local function resolveNamedTypeExpansion(
	before: types.TypeExpr,
	after: types.TypeExpr,
	beforeKey: string,
	afterKey: string,
	typeContext: TypeContext,
	state: TraversalState?
): (types.TypeExpr?, types.TypeExpr?, TraversalState?)
	local seen = if state then state.visited else {}
	local depth = if state then state.genericDepth else 0
	local visitKey = `{beforeKey}\0{afterKey}`
	if seen[visitKey] then
		return nil, nil, nil
	end

	local beforeRefName = if before.tag == TypeTag.Reference and not before.prefix then before.name else nil
	local afterRefName = if after.tag == TypeTag.Reference and not after.prefix then after.name else nil
	local oldType = if beforeRefName then typeContext.beforeTypes[beforeRefName] else nil
	local newType = if afterRefName then typeContext.afterTypes[afterRefName] else nil

	local nextBefore: types.TypeExpr? = nil
	local nextAfter: types.TypeExpr? = nil

	if beforeRefName and afterRefName and oldType and newType then
		nextBefore = instantiateTypeExport(oldType, before.parameters, depth)
		nextAfter = instantiateTypeExport(newType, after.parameters, depth)
	elseif beforeRefName and not afterRefName and oldType then
		nextBefore = instantiateTypeExport(oldType, before.parameters, depth)
		nextAfter = after
	elseif afterRefName and not beforeRefName and newType then
		nextBefore = before
		nextAfter = instantiateTypeExport(newType, after.parameters, depth)
	end

	if not nextBefore or not nextAfter then
		return nil, nil, nil
	end

	local nextVisited: { [string]: boolean } = table.clone(seen)
	nextVisited[visitKey] = true
	return nextBefore, nextAfter, {
		visited = nextVisited,
		genericDepth = depth,
	}
end

local function diffOptionalityChange(
	before: types.TypeExpr,
	after: types.TypeExpr,
	wasOptional: boolean,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
)
	local beforeSig = formatType(before)
	local afterSig = formatType(after)
	local beforeInner = unwrapOptional(before)
	local afterInner = unwrapOptional(after)

	if formatTypeKey(beforeInner) == formatTypeKey(afterInner) then
		if wasOptional then
			local severity = if variance == Variance.Covariant then Severity.NonBreaking else Severity.Breaking
			local message = if variance == Variance.Covariant
				then "Narrowed return from optional to non-optional"
				else "Changed from optional to required"
			pushChange(changes, exportKind, ChangeKind.Modified, severity, path, message, beforeSig, afterSig)
		else
			local severity = if variance == Variance.Contravariant then Severity.Additive else Severity.Breaking
			local message = if variance == Variance.Contravariant
				then "Made parameter optional"
				else "Changed from required to optional"
			pushChange(changes, exportKind, ChangeKind.Modified, severity, path, message, beforeSig, afterSig)
		end
		if typeContext then
			diffTypeExprs(beforeInner, afterInner, variance, exportKind, path, changes, typeContext, state)
		end
		return
	end

	if (wasOptional and variance == Variance.Covariant) or (not wasOptional and variance == Variance.Contravariant) then
		diffTypeExprs(beforeInner, afterInner, variance, exportKind, path, changes, typeContext, state)
		return
	end

	pushChange(
		changes,
		exportKind,
		ChangeKind.Modified,
		Severity.Breaking,
		path,
		"Changed optionality and type",
		beforeSig,
		afterSig
	)
end

local function diffReferenceExpressions(
	before: types.TypeExpr,
	after: types.TypeExpr,
	beforeKey: string,
	afterKey: string,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
): boolean
	if before.tag ~= TypeTag.Reference or after.tag ~= TypeTag.Reference then
		return false
	end

	if before.prefix == after.prefix and before.name == after.name then
		if
			beforeKey == afterKey
			and typeContext
			and before.parameters
			and after.parameters
			and #before.parameters == #after.parameters
		then
			for index = 1, #before.parameters do
				diffTypeExprs(
					before.parameters[index],
					after.parameters[index],
					Variance.Invariant,
					exportKind,
					`{path}<{index}>`,
					changes,
					typeContext,
					state
				)
			end
			return true
		end
		return false
	end

	local beforeSig = formatType(before)
	local afterSig = formatType(after)
	local beforeIsUnknown = before.prefix == nil and before.name == "unknown"
	local afterIsUnknown = after.prefix == nil and after.name == "unknown"

	if beforeIsUnknown and not afterIsUnknown then
		local severity = if variance == Variance.Covariant then Severity.NonBreaking else Severity.Breaking
		pushChange(
			changes,
			exportKind,
			ChangeKind.Modified,
			severity,
			path,
			"Narrowed from unknown",
			beforeSig,
			afterSig
		)
		return true
	elseif not beforeIsUnknown and afterIsUnknown then
		local severity = if variance == Variance.Contravariant then Severity.Additive else Severity.Breaking
		pushChange(changes, exportKind, ChangeKind.Modified, severity, path, "Widened to unknown", beforeSig, afterSig)
		return true
	end

	return false
end

diffTypeExprs = function(
	before: types.TypeExpr,
	after: types.TypeExpr,
	variance: types.Variance,
	exportKind: types.ExportKind,
	path: string,
	changes: { types.ApiChange },
	typeContext: TypeContext?,
	state: TraversalState?
): ()
	local beforeKey = formatTypeKey(before)
	local afterKey = formatTypeKey(after)
	local hasReferencedType = typeContext ~= nil
		and (referencesKnownType(before, typeContext.beforeTypes) or referencesKnownType(after, typeContext.afterTypes))

	if beforeKey == afterKey and not hasReferencedType then
		return
	end

	if typeContext then
		local expandedBefore, expandedAfter, nextState =
			resolveNamedTypeExpansion(before, after, beforeKey, afterKey, typeContext, state)
		if expandedBefore and expandedAfter then
			diffTypeExprs(expandedBefore, expandedAfter, variance, exportKind, path, changes, typeContext, nextState)
			return
		end
	end

	local wasOptional = isOptionalExpr(before)
	local isOptional = isOptionalExpr(after)
	if wasOptional ~= isOptional then
		diffOptionalityChange(before, after, wasOptional, variance, exportKind, path, changes, typeContext, state)
		return
	end

	if wasOptional and isOptional then
		diffTypeExprs(
			unwrapOptional(before),
			unwrapOptional(after),
			variance,
			exportKind,
			path,
			changes,
			typeContext,
			state
		)
		return
	end

	if before.tag == TypeTag.Table and after.tag == TypeTag.Table then
		diffTables(before, after, variance, exportKind, path, changes, typeContext, state)
		return
	end

	if before.tag == TypeTag.Function and after.tag == TypeTag.Function then
		diffFunctions(before, after, variance, exportKind, path, changes, typeContext, state)
		return
	end

	if before.tag == TypeTag.Array and after.tag == TypeTag.Array and before.inner and after.inner then
		if before.access ~= after.access then
			local severity = classifyAccessChange(before.access, after.access, variance)
			pushChange(
				changes,
				exportKind,
				ChangeKind.Modified,
				severity,
				path,
				`Changed array access from "{before.access or "read/write"}" to "{after.access or "read/write"}"`,
				formatType(before),
				formatType(after)
			)
		end
		-- Unannotated array elements follow the surrounding variance, matching
		-- unannotated table properties above.
		diffTypeExprs(before.inner, after.inner, variance, exportKind, `{path}[]`, changes, typeContext, state)
		return
	end

	if before.tag == TypeTag.Union or after.tag == TypeTag.Union then
		if diffUnions(before, after, variance, exportKind, path, changes, typeContext, state) then
			return
		end
	end

	if
		before.tag == TypeTag.Intersection
		and after.tag == TypeTag.Intersection
		and before.members
		and after.members
		and #before.members == #after.members
		and beforeKey == afterKey
	then
		for index = 1, #before.members do
			diffTypeExprs(
				before.members[index],
				after.members[index],
				variance,
				exportKind,
				path,
				changes,
				typeContext,
				state
			)
		end
		return
	end

	if
		diffReferenceExpressions(
			before,
			after,
			beforeKey,
			afterKey,
			variance,
			exportKind,
			path,
			changes,
			typeContext,
			state
		)
	then
		return
	end

	if beforeKey == afterKey then
		return
	end

	pushChange(
		changes,
		exportKind,
		ChangeKind.Modified,
		Severity.Breaking,
		path,
		"Changed type",
		formatType(before),
		formatType(after)
	)
end

return table.freeze({
	diffTypeExprs = diffTypeExprs,
	diffGenerics = diffGenerics,
})
