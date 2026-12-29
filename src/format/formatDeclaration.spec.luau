local assert = require("@std/test/assert")
local parser = require("@std/syntax/parser")
local syntaxTypes = require("@std/syntax/types")
local test = require("@std/test")

local ExportKind = require("@root/enums/ExportKind")
local formatDeclaration = require("./formatDeclaration")
local parseTypeNode = require("@root/extract/parseTypeNode")
local types = require("@root/types")

local function parseTypeText(typeText: string): types.TypeExpr
	local result = parser.parse(`type T = {typeText}`)
	local stmt = result.root.statements[1] :: syntaxTypes.CstStatTypeAlias
	return parseTypeNode(stmt.type)
end

test.suite("formatDeclaration", function(suite)
	suite:case("writes short types, functions, and values on one line", function()
		local generics: { types.GenericParam } = {
			{
				name = "T",
				isPack = false,
			},
		}

		assert.eq(
			formatDeclaration(ExportKind.Type, "Story", parseTypeText("{ story: T }"), generics),
			"export type Story<T> = { story: T }"
		)
		assert.eq(formatDeclaration(ExportKind.Value, "render", parseTypeText("() -> ()")), "function render(): ()")
		assert.eq(
			formatDeclaration(ExportKind.Value, "identity", parseTypeText("<T>(value: T) -> T")),
			"function identity<T>(value: T): T"
		)
		assert.eq(
			formatDeclaration(ExportKind.Value, "collide", parseTypeText("(string, arg1: number) -> ()")),
			"function collide(arg2: string, arg1: number): ()"
		)
		assert.eq(formatDeclaration(ExportKind.Value, "beta-key", parseTypeText("() -> ()")), '["beta-key"]: () -> ()')
		assert.eq(formatDeclaration(ExportKind.Value, "VERSION", parseTypeText("string")), "VERSION: string")
	end)

	suite:case("splits long functions, tables, and unions over several lines", function()
		local longFunction = parseTypeText(
			"(story: Story, props: RenderProps, options: RenderOptions?, ...string) -> (RenderLifecycle, boolean)"
		)
		local longTable = parseTypeText("{ firstProperty: { nested: string }, secondProperty: string, third: number }")
		local longUnion = parseTypeText('"FirstLongMember" | "SecondLongMember" | "ThirdLongMember"')

		local renderedFunction = formatDeclaration(ExportKind.Value, "renderStory", longFunction)
		assert.eq(
			renderedFunction,
			"function renderStory(\n\tstory: Story,\n\tprops: RenderProps,\n\toptions: RenderOptions?,\n\t...: string\n): (RenderLifecycle, boolean)"
		)
		local ok = pcall(parser.parse, `{renderedFunction}\nend`)
		assert.eq(ok, true)
		assert.eq(
			formatDeclaration(ExportKind.Type, "Record", longTable),
			"export type Record = {\n\tfirstProperty: { nested: string },\n\tsecondProperty: string,\n\tthird: number,\n}"
		)
		assert.eq(
			formatDeclaration(ExportKind.Type, "Priority", longUnion),
			'export type Priority =\n\t| "FirstLongMember"\n\t| "SecondLongMember"\n\t| "ThirdLongMember"'
		)
	end)
end)
