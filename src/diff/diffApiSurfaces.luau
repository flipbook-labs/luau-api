local BumpKind = require("@root/enums/BumpKind")
local ChangeKind = require("@root/enums/ChangeKind")
local ExportKind = require("@root/enums/ExportKind")
local Severity = require("@root/enums/Severity")
local Variance = require("@root/enums/Variance")
local canonicalizeGenerics = require("./canonicalizeGenerics")
local diffTypes = require("./diffTypes")
local formatDeclaration = require("@root/format/formatDeclaration")
local types = require("@root/types")

local function getSortedKeys<T>(map: { [string]: T }): { string }
	local keys: { string } = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function isResolved(surface: types.ApiSurface, exportKind: types.ExportKind, name: string): boolean
	for _, warning in surface.warnings do
		if warning.exportKind == exportKind and (warning.exportName == nil or warning.exportName == name) then
			return false
		end
	end
	return true
end

--[[
	Comparing an export needs its type from both sides. When one side couldn't
	resolve it, the export would look removed, added, or changed even if nobody
	touched it. So an export with a warning on either side isn't compared.
]]
local function isComparable(
	baseline: types.ApiSurface,
	current: types.ApiSurface,
	exportKind: types.ExportKind,
	name: string
): boolean
	return isResolved(baseline, exportKind, name) and isResolved(current, exportKind, name)
end

local function computeBump(changes: { types.ApiChange }): (types.BumpKind, boolean, boolean)
	local hasBreakingValue = false
	local hasBreakingType = false
	local hasAdditive = false
	local hasNonBreaking = false

	for _, change in changes do
		if change.severity == Severity.Breaking then
			if change.exportKind == ExportKind.Type then
				hasBreakingType = true
			else
				hasBreakingValue = true
			end
		elseif change.severity == Severity.Additive then
			hasAdditive = true
		else
			hasNonBreaking = true
		end
	end

	if hasBreakingValue or hasBreakingType then
		return BumpKind.Major, hasBreakingValue, hasBreakingType
	elseif hasAdditive then
		return BumpKind.Minor, false, false
	elseif hasNonBreaking then
		return BumpKind.Patch, false, false
	end
	return BumpKind.None, false, false
end

local function stampChangeMetadata(
	changes: { types.ApiChange },
	startIndex: number,
	exportName: string,
	location: types.SourceLocation?
)
	for index = startIndex, #changes do
		changes[index].exportName = exportName
		changes[index].location = location
	end
end

local function diffApiSurfaces(baseline: types.ApiSurface, current: types.ApiSurface): types.ApiDiffReport
	local changes: { types.ApiChange } = {}
	local noLongerResolved: { types.ExportRef } = {}

	local beforeComparableTypes: { [string]: types.TypeExport } = {}
	for name, typeExport in baseline.types do
		if isResolved(baseline, ExportKind.Type, name) then
			beforeComparableTypes[name] = typeExport
		end
	end
	local afterComparableTypes: { [string]: types.TypeExport } = {}
	for name, typeExport in current.types do
		if isResolved(current, ExportKind.Type, name) then
			afterComparableTypes[name] = typeExport
		end
	end
	local typeContext: diffTypes.TypeContext = {
		beforeTypes = beforeComparableTypes,
		afterTypes = afterComparableTypes,
	}

	for _, name in getSortedKeys(baseline.values) do
		if not isComparable(baseline, current, ExportKind.Value, name) then
			if isResolved(baseline, ExportKind.Value, name) then
				table.insert(noLongerResolved, {
					exportKind = ExportKind.Value,
					name = name,
				})
			end
			continue
		end
		local oldExport = baseline.values[name]
		local newExport = current.values[name]
		if not newExport then
			table.insert(changes, {
				exportKind = ExportKind.Value,
				changeKind = ChangeKind.Removed,
				severity = Severity.Breaking,
				exportName = name,
				path = name,
				message = `Removed value export "{name}"`,
				before = oldExport.signature,
				location = oldExport.location,
				declaration = formatDeclaration(ExportKind.Value, name, oldExport.type),
			})
		else
			local oldValue = canonicalizeGenerics(oldExport.type)
			local newValue = canonicalizeGenerics(newExport.type)
			local startIndex = #changes + 1
			diffTypes.diffTypeExprs(
				oldValue,
				newValue,
				Variance.Covariant,
				ExportKind.Value,
				name,
				changes,
				typeContext
			)
			stampChangeMetadata(changes, startIndex, name, oldExport.location)
		end
	end

	for _, name in getSortedKeys(current.values) do
		if not isComparable(baseline, current, ExportKind.Value, name) then
			continue
		end
		if not baseline.values[name] then
			local newExport = current.values[name]
			table.insert(changes, {
				exportKind = ExportKind.Value,
				changeKind = ChangeKind.Added,
				severity = Severity.Additive,
				exportName = name,
				path = name,
				message = `Added value export "{name}"`,
				after = newExport.signature,
				location = newExport.location,
				declaration = formatDeclaration(ExportKind.Value, name, newExport.type),
			})
		end
	end

	for _, name in getSortedKeys(baseline.types) do
		if not isComparable(baseline, current, ExportKind.Type, name) then
			if isResolved(baseline, ExportKind.Type, name) then
				table.insert(noLongerResolved, {
					exportKind = ExportKind.Type,
					name = name,
				})
			end
			continue
		end
		local oldType = baseline.types[name]
		local newType = current.types[name]
		if not newType then
			table.insert(changes, {
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Removed,
				severity = Severity.Breaking,
				exportName = name,
				path = name,
				message = `Removed exported type "{name}"`,
				before = oldType.signature,
				location = oldType.location,
				declaration = formatDeclaration(ExportKind.Type, name, oldType.type, oldType.generics),
			})
		else
			local oldBody, oldGenerics = canonicalizeGenerics(oldType.type, oldType.generics)
			local newBody, newGenerics = canonicalizeGenerics(newType.type, newType.generics)
			local startIndex = #changes + 1
			diffTypes.diffGenerics(oldGenerics, newGenerics, ExportKind.Type, name, changes, typeContext)
			diffTypes.diffTypeExprs(oldBody, newBody, Variance.Invariant, ExportKind.Type, name, changes, typeContext)
			stampChangeMetadata(changes, startIndex, name, oldType.location)
		end
	end

	for _, name in getSortedKeys(current.types) do
		if not isComparable(baseline, current, ExportKind.Type, name) then
			continue
		end
		if not baseline.types[name] then
			local newType = current.types[name]
			table.insert(changes, {
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Added,
				severity = Severity.Additive,
				exportName = name,
				path = name,
				message = `Added exported type "{name}"`,
				after = newType.signature,
				location = newType.location,
				declaration = formatDeclaration(ExportKind.Type, name, newType.type, newType.generics),
			})
		end
	end

	local warnings: { types.ApiWarning } = {}
	local seenWarnings: { [string]: boolean } = {}
	for _, warningList in { baseline.warnings, current.warnings } do
		for _, warning in warningList do
			local key = `{warning.exportName or ""}\0{warning.message}`
			if not seenWarnings[key] then
				seenWarnings[key] = true
				table.insert(warnings, warning)
			end
		end
	end

	local bump, hasBreaking, hasBreakingTypes = computeBump(changes)

	return {
		schemaVersion = 1,
		baselineRef = baseline.ref or "baseline",
		currentRef = current.ref or "current",
		entryModule = current.entryModule,
		recommendedBump = bump,
		hasBreakingChanges = hasBreaking,
		hasBreakingTypeChanges = hasBreakingTypes,
		changes = changes,
		noLongerResolved = noLongerResolved,
		warnings = warnings,
	}
end

return diffApiSurfaces
