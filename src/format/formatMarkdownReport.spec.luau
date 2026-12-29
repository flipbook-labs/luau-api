local assert = require("@std/test/assert")
local test = require("@std/test")

local BumpKind = require("@root/enums/BumpKind")
local ChangeKind = require("@root/enums/ChangeKind")
local ExportKind = require("@root/enums/ExportKind")
local Severity = require("@root/enums/Severity")
local formatMarkdownReport = require("./formatMarkdownReport")
local serializeJson = require("./serializeJson")
local types = require("@root/types")

local function makeReport(changes: { types.ApiChange }, noLongerResolved: { types.ExportRef }?): types.ApiDiffReport
	local hasBreakingChanges = false
	local hasBreakingTypeChanges = false
	for _, change in changes do
		if change.severity == Severity.Breaking then
			if change.exportKind == ExportKind.Type then
				hasBreakingTypeChanges = true
			else
				hasBreakingChanges = true
			end
		end
	end
	return {
		schemaVersion = 1,
		baselineRef = "v1.17.0",
		currentRef = "ae7ffbd47e2e29eb61b82e439eda2058ff19591d",
		entryModule = "src/init.luau",
		recommendedBump = if hasBreakingChanges or hasBreakingTypeChanges then BumpKind.Major else BumpKind.Minor,
		hasBreakingChanges = hasBreakingChanges,
		hasBreakingTypeChanges = hasBreakingTypeChanges,
		changes = changes,
		noLongerResolved = noLongerResolved or {},
		warnings = {},
	}
end

local loadChange: types.ApiChange = {
	exportKind = ExportKind.Value,
	changeKind = ChangeKind.Modified,
	severity = Severity.Breaking,
	exportName = "load",
	path = "load(id)",
	message = "Changed type",
	before = "string | number",
	after = "Id<string>",
}

local newExport: types.ApiChange = {
	exportKind = ExportKind.Type,
	changeKind = ChangeKind.Added,
	severity = Severity.Additive,
	exportName = "Id",
	path = "Id",
	message = 'Added exported type "Id"',
	after = "T | number",
	declaration = "export type Id<T> = T | number",
}

test.suite("formatMarkdownReport and serializeJson", function(suite)
	suite:case("renders commit SHAs raw without backticks while keeping tags backticked", function()
		local markdown = formatMarkdownReport(makeReport({ loadChange }))

		assert.strContains(
			markdown,
			"Comparing ae7ffbd47e2e29eb61b82e439eda2058ff19591d with `v1.17.0`: 1 breaking change."
		)
		assert.eq(markdown:find("`ae7ffbd47e2e29eb61b82e439eda2058ff19591d`", 1, true), nil)
	end)

	suite:case("formats each top-level export in one row with human-readable parameter and return labels", function()
		local returnChange: types.ApiChange = {
			exportKind = ExportKind.Value,
			changeKind = ChangeKind.Modified,
			severity = Severity.Breaking,
			exportName = "createNumberControl",
			path = "createNumberControl()",
			message = "Changed type",
			before = "SliderControl",
			after = "NumberControl",
		}

		local markdown = formatMarkdownReport(makeReport({ loadChange, returnChange }))

		assert.strContains(markdown, "2 breaking changes")
		assert.strContains(markdown, "| Export | Summary |")
		assert.strContains(markdown, "| `load` | Parameter `id` changed from `string \\| number` to `Id<string>` |")
		assert.strContains(
			markdown,
			"| `createNumberControl` | Return type changed from `SliderControl` to `NumberControl` |"
		)
	end)

	suite:case("rolls up three or more changes on one top-level export into a single summary row", function()
		local changes: { types.ApiChange } = {
			{
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Modified,
				severity = Severity.Breaking,
				exportName = "Story",
				path = "Story.controls",
				message = "Changed from optional to required",
			},
			{
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Removed,
				severity = Severity.Breaking,
				exportName = "Story",
				path = "Story.id",
				message = 'Removed property "id"',
			},
			{
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Modified,
				severity = Severity.Breaking,
				exportName = "Story",
				path = "Story.name",
				message = "Changed type",
				before = "string",
				after = "number",
			},
			{
				exportKind = ExportKind.Type,
				changeKind = ChangeKind.Removed,
				severity = Severity.Breaking,
				exportName = "Story",
				path = "Story.summary",
				message = 'Removed property "summary"',
			},
		}

		local markdown = formatMarkdownReport(makeReport(changes))

		assert.strContains(markdown, "| `Story` | 4 changes (`.controls`, `.id`, `.name`, +1 more) |")
	end)

	suite:case("links only the baseline source definition and separates the linked entry module footer", function()
		local locatedChange = table.clone(loadChange)
		locatedChange.location = {
			file = "src/load.luau",
			line = 18,
		}

		local markdown = formatMarkdownReport(makeReport({ locatedChange }), {
			repoUrl = "https://github.com/flipbook-labs/storyteller/",
			runUrl = "https://github.com/flipbook-labs/storyteller/actions/runs/99",
		})

		assert.strContains(markdown, "| Export | Summary | Previous |")
		assert.strContains(
			markdown,
			"[load.luau:18](https://github.com/flipbook-labs/storyteller/blob/v1.17.0/src/load.luau#L18)"
		)
		assert.eq(markdown:find("blob/ae7ffbd47e2e29eb61b82e439eda2058ff19591d/src/load.luau", 1, true), nil)
		assert.strContains(
			markdown,
			"---\n\n<sub>The public API is every value and type that [`src/init.luau`](https://github.com/flipbook-labs/storyteller/blob/ae7ffbd47e2e29eb61b82e439eda2058ff19591d/src/init.luau) exports."
		)
	end)

	suite:case("escapes types in a message so GitHub doesn't read them as HTML", function()
		local change = table.clone(loadChange)
		change.message = "Removed union member Id<string>"

		local markdown = formatMarkdownReport(makeReport({ change }))

		assert.strContains(markdown, "Parameter `id`: Removed union member Id&lt;string>")
	end)

	suite:case("merges same-named value and type new exports under one uncollapsed bold header", function()
		local valueExport: types.ApiChange = {
			exportKind = ExportKind.Value,
			changeKind = ChangeKind.Added,
			severity = Severity.Additive,
			exportName = "RequestPriority",
			path = "RequestPriority",
			message = 'Added value export "RequestPriority"',
			declaration = 'RequestPriority: { Background: "Background", Interactive: "Interactive" }',
		}
		local typeExport: types.ApiChange = {
			exportKind = ExportKind.Type,
			changeKind = ChangeKind.Added,
			severity = Severity.Additive,
			exportName = "RequestPriority",
			path = "RequestPriority",
			message = 'Added exported type "RequestPriority"',
			declaration = 'export type RequestPriority = "Background" | "Interactive"',
		}

		local markdown = formatMarkdownReport(makeReport({
			valueExport,
			newExport,
			typeExport,
			loadChange,
		}))

		assert.strContains(markdown, "1 breaking change, 2 new exports.")
		assert.eq(markdown:find("<summary>✨", 1, true), nil)
		assert.strContains(
			markdown,
			'### ✨ New exports\n\n**RequestPriority**\n\n```luau\nRequestPriority: { Background: "Background", Interactive: "Interactive" }\nexport type RequestPriority = "Background" | "Interactive"\n```'
		)
		assert.strContains(markdown, "**Id**\n\n```luau\nexport type Id<T> = T | number\n```")
	end)

	suite:case("shows a removed export under breaking changes", function()
		local markdown = formatMarkdownReport(makeReport({
			{
				exportKind = ExportKind.Value,
				changeKind = ChangeKind.Removed,
				severity = Severity.Breaking,
				exportName = "load",
				path = "load",
				message = 'Removed value export "load"',
				before = "() -> ()",
				declaration = "load: () -> ()",
			},
		}))

		assert.strContains(markdown, "**1 removed export**\n\n```luau\nload: () -> ()\n```")
	end)

	suite:case("merges regressed and warned unchecked exports cleanly without repeating names", function()
		local report = makeReport({ loadChange }, {
			{
				exportKind = ExportKind.Value,
				name = "render",
			},
		})
		report.warnings = {
			{
				exportKind = ExportKind.Value,
				exportName = "render",
				message = 'Skipped value export "render" because luau-lsp --annotate failed to print its type',
			},
		}

		local markdown = formatMarkdownReport(report)

		assert.eq(markdown:find("> [!CAUTION]", 1, true), nil)
		assert.eq(markdown:find("> [!WARNING]", 1, true), nil)
		assert.eq(markdown:find("<summary>🔍", 1, true), nil)
		assert.strContains(markdown, "1 breaking change, 1 unchecked export.")
		assert.strContains(markdown, "### 🔍 Unchecked exports")
		assert.strContains(
			markdown,
			"Resolved in `v1.17.0` but not in ae7ffbd47e2e29eb61b82e439eda2058ff19591d, so changes couldn't be checked."
		)
		assert.strContains(markdown, "| `render` | `luau-lsp --annotate` failed to print its type |")

		local breakingAt = markdown:find("### 💥 Breaking changes", 1, true)
		local uncheckedAt = markdown:find("### 🔍 Unchecked exports", 1, true)
		assert.that(breakingAt ~= nil and uncheckedAt ~= nil and uncheckedAt > breakingAt)
	end)

	suite:case("surfaces breaking type changes and compatible changes under consistent headings", function()
		local report: types.ApiDiffReport = {
			schemaVersion = 1,
			baselineRef = "v1.17.0",
			currentRef = "HEAD",
			entryModule = "src/init.luau",
			recommendedBump = BumpKind.Major,
			hasBreakingChanges = false,
			hasBreakingTypeChanges = true,
			changes = {
				{
					exportKind = ExportKind.Type,
					changeKind = ChangeKind.Modified,
					severity = Severity.Breaking,
					exportName = "Story",
					path = "Story.controls",
					message = "Changed from optional to required",
					before = "StoryControlsSchema?",
					after = "StoryControlsSchema",
				},
				{
					exportKind = ExportKind.Type,
					changeKind = ChangeKind.Removed,
					severity = Severity.Breaking,
					exportName = "LegacyStory",
					path = "LegacyStory",
					message = 'Removed exported type "LegacyStory"',
					before = "{ name: string }",
					declaration = "export type LegacyStory = { name: string }",
				},
				{
					exportKind = ExportKind.Value,
					changeKind = ChangeKind.Added,
					severity = Severity.Additive,
					exportName = "loadStories",
					path = "loadStories(storyId)",
					message = 'Added optional parameter "storyId"',
					after = "string?",
				},
			},
			noLongerResolved = {},
			warnings = {
				{
					exportName = "dynamicExport",
					message = "Could not resolve dynamic export type",
				},
			},
		}

		local markdown = formatMarkdownReport(report)

		assert.strContains(markdown, "2 breaking changes, 1 compatible change, 1 unchecked export.")
		assert.eq(markdown:find("> [!CAUTION]", 1, true), nil)
		assert.eq(markdown:find("version bump", 1, true), nil)
		assert.strContains(markdown, "### 💥 Breaking changes")
		assert.eq(markdown:find("#### Types", 1, true), nil)
		assert.strContains(markdown, "| `Story` | `.controls`: Changed from optional to required |")
		assert.strContains(
			markdown,
			"**1 removed type export**\n\n```luau\nexport type LegacyStory = { name: string }\n```"
		)
		assert.strContains(markdown, "### 🌱 Compatible changes")
		assert.strContains(markdown, '| `loadStories` | Added optional parameter "storyId" |')
		assert.strContains(markdown, "<summary>🔍 <b>Unchecked exports (1)</b></summary>")
		assert.strContains(markdown, "dynamicExport")
	end)

	suite:case("splits breaking values and types into subheadings when both exist", function()
		local typeChange: types.ApiChange = {
			exportKind = ExportKind.Type,
			changeKind = ChangeKind.Modified,
			severity = Severity.Breaking,
			exportName = "BooleanControl",
			path = "BooleanControl.type",
			message = "Changed type",
			before = "ControlType",
			after = '"Boolean"',
		}

		local markdown = formatMarkdownReport(makeReport({ loadChange, typeChange, newExport }))

		assert.strContains(markdown, "2 breaking changes, 1 new export.")
		assert.strContains(markdown, "### 💥 Breaking changes\n\n#### Values")
		assert.strContains(markdown, "#### Types")
		assert.strContains(markdown, "| `load` | Parameter `id` changed from `string \\| number` to `Id<string>` |")
		assert.strContains(markdown, '| `BooleanControl` | `.type` changed from `ControlType` to `"Boolean"` |')
		assert.strContains(markdown, "### ✨ New exports\n\n**Id**\n\n```luau\nexport type Id<T> = T | number\n```")
	end)

	suite:case("renders an unchanged message when there are no API differences", function()
		local report: types.ApiDiffReport = {
			schemaVersion = 1,
			baselineRef = "v1.17.0",
			currentRef = "HEAD",
			entryModule = "src/init.luau",
			recommendedBump = BumpKind.None,
			hasBreakingChanges = false,
			hasBreakingTypeChanges = false,
			changes = {},
			noLongerResolved = {},
			warnings = {},
		}

		local markdown = formatMarkdownReport(report)

		assert.strContains(markdown, "no changes.")
	end)

	suite:case("serializes empty maps in ApiSurface IR as JSON objects rather than arrays", function()
		local surface: types.ApiSurface = {
			schemaVersion = 1,
			entryModule = "src/init.luau",
			ref = "HEAD",
			values = {},
			types = {},
			warnings = {},
		}

		local encoded = serializeJson(surface, false)

		assert.strContains(encoded, '"values":{}')
		assert.strContains(encoded, '"types":{}')
		assert.strContains(encoded, '"warnings":[]')
	end)

	suite:case("doesn't claim the API is unchanged when some exports could not be compared", function()
		local markdown = formatMarkdownReport({
			schemaVersion = 1,
			baselineRef = "v1.0.0",
			currentRef = "HEAD",
			entryModule = "src/init.luau",
			recommendedBump = BumpKind.None,
			hasBreakingChanges = false,
			hasBreakingTypeChanges = false,
			changes = {},
			noLongerResolved = {},
			warnings = {
				{
					exportKind = ExportKind.Value,
					exportName = "render",
					message = "render is unresolved",
				},
			},
		})

		assert.eq(markdown:find("no changes.", 1, true), nil)
		assert.strContains(markdown, "1 unchecked export.")
		assert.strContains(markdown, "render is unresolved")
	end)
end)
