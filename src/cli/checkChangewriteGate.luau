local parser = require("@std/syntax/parser")
local syntaxTypes = require("@std/syntax/types")

local ExportKind = require("@root/enums/ExportKind")
local types = require("@root/types")

export type Options = {
	-- Defaults to true so breaking or unresolved type exports fail the gate unless opted out.
	gateTypes: boolean?,
}

export type Result = {
	isAllowed: boolean,
	matchingEntries: { string },
	unresolvedValues: { string },
	unresolvedTypes: { string },
}

local function hasBreakingFlag(expr: syntaxTypes.CstExpr): boolean
	if expr.tag ~= "table" then
		return false
	end
	for _, item in expr.entries do
		if item.kind == "list" and item.value.tag == "string" then
			if (item.value :: syntaxTypes.CstExprConstantString).value.text:lower() == "breaking" then
				return true
			end
		end
	end
	return false
end

local function isBreakingEntry(source: string): boolean
	local ok, parsed = pcall(parser.parse, source)
	if not ok then
		return false
	end

	for _, stmt in parsed.root.statements do
		if stmt.tag == "return" then
			local first = stmt.expressions[1]
			if first and first.tag == "table" then
				local tbl = first :: syntaxTypes.CstExprTable
				for _, entry in tbl.entries do
					if entry.kind == "record" then
						local key = entry.key.text
						if key == "bump" and entry.value.tag == "string" then
							if (entry.value :: syntaxTypes.CstExprConstantString).value.text == "major" then
								return true
							end
						elseif key == "flags" and hasBreakingFlag(entry.value) then
							return true
						end
					end
				end
			end
		end
	end

	return false
end

local function checkChangewriteGate(
	report: types.ApiDiffReport,
	entries: { [string]: string },
	options: Options?
): Result
	local shouldGateTypes = if options and options.gateTypes ~= nil then options.gateTypes else true

	local unresolvedValues: { string } = {}
	local unresolvedTypes: { string } = {}
	for _, export in report.noLongerResolved do
		if export.exportKind == ExportKind.Value then
			table.insert(unresolvedValues, export.name)
		elseif export.exportKind == ExportKind.Type then
			table.insert(unresolvedTypes, export.name)
		end
	end
	table.sort(unresolvedValues)
	table.sort(unresolvedTypes)

	local needsBreakingEntry = report.hasBreakingChanges
		or #unresolvedValues > 0
		or (shouldGateTypes and (report.hasBreakingTypeChanges or #unresolvedTypes > 0))

	if not needsBreakingEntry then
		return {
			isAllowed = true,
			matchingEntries = {},
			unresolvedValues = unresolvedValues,
			unresolvedTypes = unresolvedTypes,
		}
	end

	local matching: { string } = {}
	for filename, content in entries do
		if filename:match("%.luau$") and isBreakingEntry(content) then
			table.insert(matching, filename)
		end
	end

	table.sort(matching)
	return {
		isAllowed = #matching > 0,
		matchingEntries = matching,
		unresolvedValues = unresolvedValues,
		unresolvedTypes = unresolvedTypes,
	}
end

return checkChangewriteGate
