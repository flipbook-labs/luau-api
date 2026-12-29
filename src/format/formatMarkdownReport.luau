local ChangeKind = require("@root/enums/ChangeKind")
local ExportKind = require("@root/enums/ExportKind")
local Severity = require("@root/enums/Severity")
local types = require("@root/types")

local MAX_INLINE_TYPE_LENGTH = 40
local MAX_EXPANDED_CHANGES = 2
local MAX_LISTED_SUBPATHS = 3

export type Options = {
	-- Base repository URL used to link baseline source definitions and the entry module.
	repoUrl: string?,
	-- The CI run that made the report, which the footer links to.
	runUrl: string?,
}

type ExportGroup = {
	name: string,
	location: types.SourceLocation?,
	changes: { types.ApiChange },
}

local function pluralize(count: number, noun: string): string
	return `{count} {noun}{if count == 1 then "" else "s"}`
end

local function isCommitSha(ref: string): boolean
	return #ref >= 7 and #ref <= 40 and ref:match("^[0-9a-fA-F]+$") ~= nil
end

-- GitHub turns bare commit SHAs into short clickable links, whereas backticking
-- them prints all 40 characters verbatim.
local function formatRef(ref: string): string
	if isCommitSha(ref) then
		return ref
	end
	return `\`{ref}\``
end

-- Types are full of `<` and `|`. Outside of code, GitHub reads `<T>` as an HTML
-- tag and drops it, and a `|` starts a new table cell.
local function escapeText(text: string): string
	local escaped = text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub("|", "\\|")
	return escaped
end

-- Writes a table cell of code. A `|` ends the cell even inside backticks, so it
-- has to be escaped.
local function formatCodeCell(code: string?): string
	if not code then
		return "–"
	end
	local escaped = code:gsub("|", "\\|")
	return `\`{escaped}\``
end

local function normalizeRepoUrl(repoUrl: string?): string?
	if not repoUrl or repoUrl == "" then
		return nil
	end
	local trimmed = repoUrl:gsub("/+$", "")
	return if trimmed ~= "" then trimmed else nil
end

local function getExportName(change: types.ApiChange): string
	if change.exportName and change.exportName ~= "" then
		return change.exportName
	end
	local prefix = change.path:match("^([^.%([<]+)")
	return prefix or change.path
end

local function getRelativePath(exportName: string, changePath: string): string
	if changePath == exportName then
		return ""
	end
	if changePath:sub(1, #exportName) == exportName then
		return changePath:sub(#exportName + 1)
	end
	return changePath
end

local function isShortInlineType(typeText: string?): boolean
	return typeText ~= nil and #typeText <= MAX_INLINE_TYPE_LENGTH and typeText:find("\n", 1, true) == nil
end

local function isDirectMemberMessage(relativePath: string, message: string): boolean
	local quoted = message:match('"([^"]+)"')
	if not quoted then
		return false
	end
	return relativePath == `.{quoted}` or relativePath == `({quoted})` or relativePath == `<{quoted}>`
end

local function formatSubpathLabel(relativePath: string): string
	if relativePath == "()" then
		return "Return type"
	end
	if relativePath == "()..." then
		return "Variadic return"
	end
	local returnIndex = relativePath:match("^%(%)#(%d+)$")
	if returnIndex then
		return `Return value #{returnIndex}`
	end
	if relativePath == "(...)" then
		return "Variadic parameters"
	end
	local paramName = relativePath:match("^%(([^%(%)]+)%)$")
	if paramName then
		return `Parameter {formatCodeCell(paramName)}`
	end
	if relativePath == "<>" then
		return "Generic parameters"
	end
	local genericName = relativePath:match("^<([^<>]+)>$")
	if genericName then
		return `Generic {formatCodeCell(genericName)}`
	end
	return formatCodeCell(relativePath)
end

local function formatSingleChangeSummary(exportName: string, change: types.ApiChange): string
	local relativePath = getRelativePath(exportName, change.path)
	local isSimpleTypeChange = change.message == "Changed type"
		and isShortInlineType(change.before)
		and isShortInlineType(change.after)

	if relativePath == "" or isDirectMemberMessage(relativePath, change.message) then
		if isSimpleTypeChange then
			return `Changed from {formatCodeCell(change.before)} to {formatCodeCell(change.after)}`
		end
		return escapeText(change.message)
	end

	local target = formatSubpathLabel(relativePath)
	if isSimpleTypeChange then
		return `{target} changed from {formatCodeCell(change.before)} to {formatCodeCell(change.after)}`
	end
	return `{target}: {escapeText(change.message)}`
end

local function formatGroupSummary(group: ExportGroup): string
	if #group.changes <= MAX_EXPANDED_CHANGES then
		local parts: { string } = {}
		for _, change in group.changes do
			table.insert(parts, formatSingleChangeSummary(group.name, change))
		end
		return table.concat(parts, "<br>")
	end

	local subpaths: { string } = {}
	local seenSubpaths: { [string]: boolean } = {}
	for _, change in group.changes do
		local relativePath = getRelativePath(group.name, change.path)
		if relativePath ~= "" and not seenSubpaths[relativePath] then
			seenSubpaths[relativePath] = true
			table.insert(subpaths, relativePath)
		end
	end

	if #subpaths == 0 then
		return pluralize(#group.changes, "change")
	end

	local preview: { string } = {}
	local listedCount = math.min(#subpaths, MAX_LISTED_SUBPATHS)
	for index = 1, listedCount do
		table.insert(preview, formatCodeCell(subpaths[index]))
	end
	if #subpaths > MAX_LISTED_SUBPATHS then
		table.insert(preview, `+{#subpaths - MAX_LISTED_SUBPATHS} more`)
	end
	return `{pluralize(#group.changes, "change")} ({table.concat(preview, ", ")})`
end

local function formatLocationCell(location: types.SourceLocation?, baselineRef: string, repoUrl: string?): string
	if not location then
		return "–"
	end
	local basename = location.file:match("[^/]+$") or location.file
	local label = `{basename}:{location.line}`
	if repoUrl then
		return `[{label}]({repoUrl}/blob/{baselineRef}/{location.file}#L{location.line})`
	end
	return formatCodeCell(label)
end

local function formatChangeTable(report: types.ApiDiffReport, changes: { types.ApiChange }, repoUrl: string?): string
	local groups: { ExportGroup } = {}
	local groupIndexes: { [string]: number } = {}
	local hasLocations = false

	for _, change in changes do
		local exportName = getExportName(change)
		local groupIndex = groupIndexes[exportName]
		if groupIndex then
			local group = groups[groupIndex]
			table.insert(group.changes, change)
			if not group.location and change.location then
				group.location = change.location
			end
		else
			table.insert(groups, {
				name = exportName,
				location = change.location,
				changes = { change },
			})
			groupIndexes[exportName] = #groups
		end
		if change.location then
			hasLocations = true
		end
	end

	local lines: { string }
	if hasLocations then
		lines = {
			"| Export | Summary | Previous |",
			"| --- | --- | --- |",
		}
	else
		lines = {
			"| Export | Summary |",
			"| --- | --- |",
		}
	end

	for _, group in groups do
		local exportCell = formatCodeCell(group.name)
		local summaryCell = formatGroupSummary(group)
		if hasLocations then
			local locationCell = formatLocationCell(group.location, report.baselineRef, repoUrl)
			table.insert(lines, `| {exportCell} | {summaryCell} | {locationCell} |`)
		else
			table.insert(lines, `| {exportCell} | {summaryCell} |`)
		end
	end
	return table.concat(lines, "\n")
end

-- Lists whole exports in a code block, with a blank line around each one that
-- takes up several lines.
local function formatDeclarations(changes: { types.ApiChange }): string
	local source = ""
	local wasMultiline = false
	for index, change in changes do
		local declaration = change.declaration or change.path
		local isMultiline = declaration:find("\n", 1, true) ~= nil
		if index > 1 then
			source ..= if isMultiline or wasMultiline then "\n\n" else "\n"
		end
		source ..= declaration
		wasMultiline = isMultiline
	end
	return `\`\`\`luau\n{source}\n\`\`\``
end

local function formatNewExports(changes: { types.ApiChange }): string
	local blocks: { string } = {}
	for _, change in changes do
		local name = getExportName(change):gsub("&", "&amp;"):gsub("<", "&lt;")
		local declaration = change.declaration or change.path
		table.insert(blocks, `**{name}**\n\n\`\`\`luau\n{declaration}\n\`\`\``)
	end
	return table.concat(blocks, "\n\n")
end

local function formatDetails(summary: string, body: string, isOpen: boolean): string
	return `<details{if isOpen then " open" else ""}>\n<summary>{summary}</summary>\n\n{body}\n\n</details>`
end

local function formatWarningTable(warnings: { types.ApiWarning }): string
	local lines = {
		"| Export | Why |",
		"| --- | --- |",
	}
	for _, warning in warnings do
		local export = if warning.exportName
			then formatCodeCell(warning.exportName)
			elseif warning.exportKind == ExportKind.Value then "Every value"
			elseif warning.exportKind == ExportKind.Type then "Every type"
			else "–"
		table.insert(lines, `| {export} | {escapeText(warning.message)} |`)
	end
	return table.concat(lines, "\n")
end

local function formatVerdict(
	breakingCount: number,
	breakingTypeCount: number,
	compatibleCount: number,
	hasUnchecked: boolean
): string
	local parts: { string } = {}
	if breakingCount > 0 then
		table.insert(parts, pluralize(breakingCount, "breaking change"))
	end
	if breakingTypeCount > 0 then
		table.insert(parts, pluralize(breakingTypeCount, "breaking type change"))
	end
	if compatibleCount > 0 then
		table.insert(parts, pluralize(compatibleCount, "compatible change"))
	end

	local verdict = if #parts > 0 then table.concat(parts, ", ") else "no changes"
	if hasUnchecked then
		return `{verdict}, but some exports couldn't be compared`
	end
	return verdict
end

-- Turns a report into the Markdown that CI posts on a pull request.
local function formatMarkdownReport(report: types.ApiDiffReport, options: Options?): string
	local repoUrl = normalizeRepoUrl(if options then options.repoUrl else nil)
	local breaking: { types.ApiChange } = {}
	local removedExports: { types.ApiChange } = {}
	local breakingTypes: { types.ApiChange } = {}
	local removedTypes: { types.ApiChange } = {}
	local compatible: { types.ApiChange } = {}
	local newExports: { types.ApiChange } = {}
	local breakingCount = 0
	local breakingTypeCount = 0

	for _, change in report.changes do
		local isBreaking = change.severity == Severity.Breaking
		local isTypeExport = change.exportKind == ExportKind.Type
		if isBreaking then
			if isTypeExport then
				breakingTypeCount += 1
			else
				breakingCount += 1
			end
		end

		-- Only a change to a whole export has a declaration.
		if change.declaration and change.changeKind == ChangeKind.Removed then
			if isTypeExport then
				table.insert(removedTypes, change)
			else
				table.insert(removedExports, change)
			end
		elseif change.declaration and change.changeKind == ChangeKind.Added then
			table.insert(newExports, change)
		elseif isBreaking then
			if isTypeExport then
				table.insert(breakingTypes, change)
			else
				table.insert(breaking, change)
			end
		else
			table.insert(compatible, change)
		end
	end

	local hasBreaking = breakingCount > 0
	local hasBreakingTypes = breakingTypeCount > 0
	local hasAnyBreaking = hasBreaking or hasBreakingTypes
	local compatibleCount = #report.changes - breakingCount - breakingTypeCount
	local hasUnchecked = #report.noLongerResolved > 0 or #report.warnings > 0
	local verdict = formatVerdict(breakingCount, breakingTypeCount, compatibleCount, hasUnchecked)
	local blocks = {
		"## 🧬 Public API",
		`Comparing {formatRef(report.currentRef)} with {formatRef(report.baselineRef)}: {verdict}.`,
	}

	if hasBreaking then
		table.insert(blocks, "### 💥 Breaking changes")
		if #breaking > 0 then
			table.insert(blocks, formatChangeTable(report, breaking, repoUrl))
		end
		if #removedExports > 0 then
			table.insert(blocks, `**{pluralize(#removedExports, "removed export")}**`)
			table.insert(blocks, formatDeclarations(removedExports))
		end
	end

	if hasBreakingTypes then
		table.insert(blocks, "### ⚠️ Breaking type changes")
		if #breakingTypes > 0 then
			table.insert(blocks, formatChangeTable(report, breakingTypes, repoUrl))
		end
		if #removedTypes > 0 then
			table.insert(blocks, `**{pluralize(#removedTypes, "removed type export")}**`)
			table.insert(blocks, formatDeclarations(removedTypes))
		end
	end

	if #newExports > 0 then
		table.insert(blocks, "### ✨ New exports")
		table.insert(blocks, formatNewExports(newExports))
	end
	-- Breaking changes are what a reviewer has to look at first. When there are any,
	-- compatible changes to existing exports start out closed.
	if #compatible > 0 then
		table.insert(
			blocks,
			formatDetails(
				`🌱 <b>{pluralize(#compatible, "compatible change")} to existing exports</b>`,
				formatChangeTable(report, compatible, repoUrl),
				not hasAnyBreaking
			)
		)
	end
	if #report.noLongerResolved > 0 then
		local names: { string } = {}
		for _, export in report.noLongerResolved do
			table.insert(names, `\`{export.name}\``)
		end
		table.insert(blocks, "### 🔍 Unchecked exports")
		table.insert(
			blocks,
			`{table.concat(names, ", ")} resolved in {formatRef(report.baselineRef)} but couldn't be resolved in {formatRef(
				report.currentRef
			)}, so changes couldn't be checked.`
		)
		if #report.warnings > 0 then
			table.insert(blocks, formatWarningTable(report.warnings))
		end
	elseif #report.warnings > 0 then
		table.insert(
			blocks,
			formatDetails(
				`🔍 <b>Unchecked exports ({#report.warnings})</b>`,
				formatWarningTable(report.warnings),
				#report.changes == 0
			)
		)
	end

	local entryLabel = if repoUrl
		then `[\`{report.entryModule}\`]({repoUrl}/blob/{report.currentRef}/{report.entryModule})`
		else `\`{report.entryModule}\``
	local footer = {
		`The public API is every value and type that {entryLabel} exports.`,
	}
	local runUrl = if options then options.runUrl else nil
	if runUrl then
		table.insert(footer, `Checked in [this CI run]({runUrl}). Each push replaces this comment.`)
	end
	table.insert(blocks, `<sub>{table.concat(footer, " ")}</sub>`)

	return table.concat(blocks, "\n\n") .. "\n"
end

return formatMarkdownReport
