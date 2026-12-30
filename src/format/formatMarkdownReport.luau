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

type NewExportGroup = {
	name: string,
	declarations: { string },
}

local function pluralize(count: number, noun: string): string
	return `{count} {noun}{if count == 1 then "" else "s"}`
end

local function isCommitSha(ref: string): boolean
	return #ref >= 7 and #ref <= 40 and ref:match("^[0-9a-fA-F]+$") ~= nil
end

-- Shortens commit SHAs to 7 characters and links them explicitly when a
-- repository URL is known, since GitHub only auto-links bare SHAs that exist in
-- the current repository and never auto-links them in job summaries.
local function formatRef(ref: string, repoUrl: string?): string
	if isCommitSha(ref) then
		local shortSha = ref:sub(1, 7)
		if repoUrl then
			return `[\`{shortSha}\`]({repoUrl}/commit/{ref})`
		end
		return shortSha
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
local function joinDeclarations(declarations: { string }): string
	local source = ""
	local wasMultiline = false
	for index, declaration in declarations do
		local isMultiline = declaration:find("\n", 1, true) ~= nil
		if index > 1 then
			source ..= if isMultiline or wasMultiline then "\n\n" else "\n"
		end
		source ..= declaration
		wasMultiline = isMultiline
	end
	return `\`\`\`luau\n{source}\n\`\`\``
end

local function formatDeclarations(changes: { types.ApiChange }): string
	local declarations: { string } = {}
	for _, change in changes do
		table.insert(declarations, change.declaration or change.path)
	end
	return joinDeclarations(declarations)
end

local function groupNewExports(changes: { types.ApiChange }): { NewExportGroup }
	local groups: { NewExportGroup } = {}
	local groupIndexes: { [string]: number } = {}
	for _, change in changes do
		local name = getExportName(change)
		local declaration = change.declaration or change.path
		local groupIndex = groupIndexes[name]
		if groupIndex then
			table.insert(groups[groupIndex].declarations, declaration)
		else
			table.insert(groups, {
				name = name,
				declarations = { declaration },
			})
			groupIndexes[name] = #groups
		end
	end
	return groups
end

local function formatNewExports(groups: { NewExportGroup }): string
	local blocks: { string } = {}
	for _, group in groups do
		local heading = group.name:gsub("&", "&amp;"):gsub("<", "&lt;")
		table.insert(blocks, `**{heading}**\n\n{joinDeclarations(group.declarations)}`)
	end
	return table.concat(blocks, "\n\n")
end

local function formatDetails(summary: string, body: string, isOpen: boolean): string
	return `<details{if isOpen then " open" else ""}>\n<summary>{summary}</summary>\n\n{body}\n\n</details>`
end

-- The Export column already names the export, so strip the redundant prefix from
-- extraction warnings when rendering the Why column.
local function formatWarningReason(message: string): string
	local trimmed = message:gsub('^Skipped value export "[^"]+" because ', "")
	trimmed = trimmed:gsub('^Skipped exported type "[^"]+" because ', "")
	trimmed = trimmed:gsub("luau%-lsp %-%-annotate", "`luau-lsp --annotate`")
	return escapeText(trimmed)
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
		table.insert(lines, `| {export} | {formatWarningReason(warning.message)} |`)
	end
	return table.concat(lines, "\n")
end

local function countUncheckedExports(report: types.ApiDiffReport): (number, boolean)
	local names: { [string]: boolean } = {}
	local count = 0
	local hasUnnamed = false

	for _, export in report.noLongerResolved do
		local key = `{export.exportKind}\0{export.name}`
		if not names[key] then
			names[key] = true
			count += 1
		end
	end
	for _, warning in report.warnings do
		if warning.exportName then
			local key = `{warning.exportKind or ""}\0{warning.exportName}`
			if not names[key] then
				names[key] = true
				count += 1
			end
		else
			hasUnnamed = true
		end
	end

	return count, hasUnnamed
end

local function warningsMatchRegressedOnly(report: types.ApiDiffReport): boolean
	if #report.warnings == 0 then
		return false
	end
	local regressed: { [string]: boolean } = {}
	for _, export in report.noLongerResolved do
		regressed[export.name] = true
	end
	for _, warning in report.warnings do
		if not warning.exportName or not regressed[warning.exportName] then
			return false
		end
	end
	return true
end

local function formatVerdict(
	breakingCount: number,
	newExportCount: number,
	compatibleCount: number,
	uncheckedCount: number,
	hasUnnamedUnchecked: boolean
): string
	local parts: { string } = {}
	if breakingCount > 0 then
		table.insert(parts, pluralize(breakingCount, "breaking change"))
	end
	if newExportCount > 0 then
		table.insert(parts, pluralize(newExportCount, "new export"))
	end
	if compatibleCount > 0 then
		table.insert(parts, pluralize(compatibleCount, "compatible change"))
	end
	if uncheckedCount > 0 then
		table.insert(parts, pluralize(uncheckedCount, "unchecked export"))
	elseif hasUnnamedUnchecked then
		table.insert(parts, "some exports couldn't be checked")
	end

	if #parts == 0 then
		return "no changes"
	end
	return table.concat(parts, ", ")
end

local function appendBreakingSection(
	blocks: { string },
	report: types.ApiDiffReport,
	breakingValues: { types.ApiChange },
	removedValues: { types.ApiChange },
	breakingTypes: { types.ApiChange },
	removedTypes: { types.ApiChange },
	repoUrl: string?
)
	local hasValueBreaks = #breakingValues > 0 or #removedValues > 0
	local hasTypeBreaks = #breakingTypes > 0 or #removedTypes > 0
	if not hasValueBreaks and not hasTypeBreaks then
		return
	end

	local hasBothKinds = hasValueBreaks and hasTypeBreaks
	table.insert(blocks, "### 💥 Breaking changes")

	if hasValueBreaks then
		if hasBothKinds then
			table.insert(blocks, "#### Values")
		end
		if #breakingValues > 0 then
			table.insert(blocks, formatChangeTable(report, breakingValues, repoUrl))
		end
		if #removedValues > 0 then
			table.insert(blocks, `**{pluralize(#removedValues, "removed export")}**`)
			table.insert(blocks, formatDeclarations(removedValues))
		end
	end

	if hasTypeBreaks then
		if hasBothKinds then
			table.insert(blocks, "#### Types")
		end
		if #breakingTypes > 0 then
			table.insert(blocks, formatChangeTable(report, breakingTypes, repoUrl))
		end
		if #removedTypes > 0 then
			table.insert(blocks, `**{pluralize(#removedTypes, "removed type export")}**`)
			table.insert(blocks, formatDeclarations(removedTypes))
		end
	end
end

-- Turns a report into the Markdown that CI posts on a pull request.
local function formatMarkdownReport(report: types.ApiDiffReport, options: Options?): string
	local repoUrl = normalizeRepoUrl(if options then options.repoUrl else nil)
	local breakingValues: { types.ApiChange } = {}
	local removedValues: { types.ApiChange } = {}
	local breakingTypes: { types.ApiChange } = {}
	local removedTypes: { types.ApiChange } = {}
	local compatible: { types.ApiChange } = {}
	local newExports: { types.ApiChange } = {}
	local breakingCount = 0

	for _, change in report.changes do
		local isBreaking = change.severity == Severity.Breaking
		local isTypeExport = change.exportKind == ExportKind.Type
		if isBreaking then
			breakingCount += 1
		end

		-- Only a change to a whole export has a declaration.
		if change.declaration and change.changeKind == ChangeKind.Removed then
			if isTypeExport then
				table.insert(removedTypes, change)
			else
				table.insert(removedValues, change)
			end
		elseif change.declaration and change.changeKind == ChangeKind.Added then
			table.insert(newExports, change)
		elseif isBreaking then
			if isTypeExport then
				table.insert(breakingTypes, change)
			else
				table.insert(breakingValues, change)
			end
		else
			table.insert(compatible, change)
		end
	end

	local newExportGroups = groupNewExports(newExports)
	local uncheckedCount, hasUnnamedUnchecked = countUncheckedExports(report)
	local verdict = formatVerdict(breakingCount, #newExportGroups, #compatible, uncheckedCount, hasUnnamedUnchecked)
	local blocks = {
		"## 🧬 Public API",
		`Comparing {formatRef(report.currentRef, repoUrl)} with {formatRef(report.baselineRef, repoUrl)}: {verdict}.`,
	}

	appendBreakingSection(blocks, report, breakingValues, removedValues, breakingTypes, removedTypes, repoUrl)

	if #newExportGroups > 0 then
		table.insert(blocks, "### ✨ New exports")
		table.insert(blocks, formatNewExports(newExportGroups))
	end
	if #compatible > 0 then
		table.insert(blocks, "### 🌱 Compatible changes")
		table.insert(blocks, formatChangeTable(report, compatible, repoUrl))
	end
	if #report.noLongerResolved > 0 then
		table.insert(blocks, "### 🔍 Unchecked exports")
		if warningsMatchRegressedOnly(report) then
			table.insert(
				blocks,
				`Resolved in {formatRef(report.baselineRef, repoUrl)} but not in {formatRef(report.currentRef, repoUrl)}, so changes couldn't be checked.`
			)
		else
			local names: { string } = {}
			for _, export in report.noLongerResolved do
				table.insert(names, `\`{export.name}\``)
			end
			table.insert(
				blocks,
				`{table.concat(names, ", ")} resolved in {formatRef(report.baselineRef, repoUrl)} but not in {formatRef(
					report.currentRef,
					repoUrl
				)}, so changes couldn't be checked.`
			)
		end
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
	table.insert(blocks, "---")
	table.insert(blocks, `<sub>{table.concat(footer, " ")}</sub>`)

	return table.concat(blocks, "\n\n") .. "\n"
end

return formatMarkdownReport
