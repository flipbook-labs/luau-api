local assert = require("@std/test/assert")
local parser = require("@std/syntax/parser")
local syntaxTypes = require("@std/syntax/types")
local test = require("@std/test")

local areTypesStructurallyEqual = require("./areTypesStructurallyEqual")
local canonicalizeGenerics = require("./canonicalizeGenerics")
local formatType = require("@root/format/formatType")
local parseTypeNode = require("@root/extract/parseTypeNode")
local types = require("@root/types")

local function parseTypeText(typeText: string): types.TypeExpr
	local result = parser.parse(`type T = {typeText}`)
	local stmt = result.root.statements[1] :: syntaxTypes.CstStatTypeAlias
	return parseTypeNode(stmt.type)
end

local function makeTypeExports(
	specs: { [string]: { generics: { { name: string, default: string? } }?, body: string } }
): { [string]: types.TypeExport }
	local exported: { [string]: types.TypeExport } = {}
	for name, spec in specs do
		local expr = parseTypeText(spec.body)
		local generics: { types.GenericParam } = {}
		if spec.generics then
			for _, item in spec.generics do
				table.insert(generics, {
					name = item.name,
					isPack = false,
					default = if item.default then parseTypeText(item.default) else nil,
				})
			end
		end
		exported[name] = {
			name = name,
			generics = generics,
			type = expr,
			signature = formatType(expr),
		}
	end
	return exported
end

test.suite("areTypesStructurallyEqual", function(suite)
	suite:case("matches renamed, inlined, and defaulted generic aliases while rejecting differing bodies", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				OldPriority = { body = '"Background" | "Interactive"' },
				Box = {
					generics = { { name = "T", default = "string" } },
					body = "{ item: T }",
				},
			}),
			afterTypes = makeTypeExports({
				NewPriority = { body = '"Interactive" | "Background"' },
				DifferentPriority = { body = '"Background" | "Urgent"' },
				Wrapper = {
					generics = { { name = "U", default = "string" } },
					body = "{ item: U }",
				},
			}),
		}

		assert.eq(areTypesStructurallyEqual(parseTypeText("OldPriority"), parseTypeText("NewPriority"), context), true)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("OldPriority"), parseTypeText("DifferentPriority"), context),
			false
		)
		assert.eq(areTypesStructurallyEqual(parseTypeText("Box<>"), parseTypeText("{ item: string }"), context), true)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("Box<OldPriority>"), parseTypeText("Wrapper<NewPriority>"), context),
			true
		)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("Box<number>"), parseTypeText("Wrapper<string>"), context),
			false
		)
	end)

	suite:case("short-circuits identical reference names without expanding changed definitions", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				Payload = { body = "{ a: string }" },
			}),
			afterTypes = makeTypeExports({
				Payload = { body = "{ a: string, b: number }" },
			}),
		}

		assert.eq(areTypesStructurallyEqual(parseTypeText("Payload"), parseTypeText("Payload"), context), true)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("{ value: Payload }"), parseTypeText("{ value: Payload }"), context),
			true
		)
	end)

	suite:case("flattens nested union and intersection aliases across member order", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				BasePriority = { body = '"Background" | "Interactive"' },
				Named = { body = "{ name: string }" },
				Timed = { body = "{ timestamp: number }" },
			}),
			afterTypes = makeTypeExports({
				ExtraPriority = { body = '"Interactive" | "Low"' },
				NamedAndTimed = { body = "{ timestamp: number } & { name: string }" },
			}),
		}

		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText('BasePriority | "Low"'),
				parseTypeText('"Background" | ExtraPriority'),
				context
			),
			true
		)
		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText('BasePriority | "Low"'),
				parseTypeText('"Background" | "Interactive"'),
				context
			),
			false
		)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("Named & Timed"), parseTypeText("NamedAndTimed"), context),
			true
		)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("Named & Timed"), parseTypeText("{ name: string }"), context),
			false
		)
	end)

	suite:case("distinguishes table property, array, and indexer access modifiers", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				OldKey = { body = "string" },
				OldVal = { body = "number" },
			}),
			afterTypes = makeTypeExports({
				NewKey = { body = "string" },
				NewVal = { body = "number" },
			}),
		}

		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText("{ [OldKey]: OldVal }"),
				parseTypeText("{ [NewKey]: NewVal }"),
				context
			),
			true
		)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("{ read x: OldVal }"), parseTypeText("{ x: NewVal }"), context),
			false
		)
		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText("{ read [OldKey]: OldVal }"),
				parseTypeText("{ [NewKey]: NewVal }"),
				context
			),
			false
		)
		assert.eq(
			areTypesStructurallyEqual(parseTypeText("{ read OldKey }"), parseTypeText("{ NewKey }"), context),
			false
		)
	end)

	suite:case("compares variadic function packs and respects initialDepth for nested generics", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				OldId = { body = "string" },
				Factory = { body = "{ make: <U>() -> U }" },
			}),
			afterTypes = makeTypeExports({
				NewId = { body = "string" },
			}),
		}

		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText("(...OldId) -> (boolean, ...OldId)"),
				parseTypeText("(...NewId) -> (boolean, ...NewId)"),
				context
			),
			true
		)
		assert.eq(
			areTypesStructurallyEqual(
				parseTypeText("(...OldId) -> ...OldId"),
				parseTypeText("(...NewId) -> ...number"),
				context
			),
			false
		)

		-- Canonicalize `<T>(box: { make: <U>() -> T }) -> ()` so `T` is `#1.1`
		-- and `U` is `#2.1`, then verify comparing `Factory` at depth 1 catches
		-- the difference instead of colliding `Factory`'s `U` with `#1.1`.
		local outerFn = canonicalizeGenerics(parseTypeText("<T>(box: { make: <U>() -> T }) -> ()"))
		local outerBox = (outerFn.params :: { types.FunctionParam })[1].type
		assert.eq(areTypesStructurallyEqual(parseTypeText("Factory"), outerBox, context, 1), false)

		local matchingFn = canonicalizeGenerics(parseTypeText("<T>(box: { make: <V>() -> V }) -> ()"))
		local matchingBox = (matchingFn.params :: { types.FunctionParam })[1].type
		assert.eq(areTypesStructurallyEqual(parseTypeText("Factory"), matchingBox, context, 1), true)
	end)

	suite:case("handles identical and differing recursive aliases without infinite loops", function()
		local context: areTypesStructurallyEqual.TypeContext = {
			beforeTypes = makeTypeExports({
				TreeA = { body = "{ value: number, next: TreeA? }" },
			}),
			afterTypes = makeTypeExports({
				TreeB = { body = "{ value: number, next: TreeB? }" },
				TreeWithTag = { body = "{ value: number, tag: string, next: TreeWithTag? }" },
			}),
		}

		assert.eq(areTypesStructurallyEqual(parseTypeText("TreeA"), parseTypeText("TreeB"), context), true)
		assert.eq(areTypesStructurallyEqual(parseTypeText("TreeA"), parseTypeText("TreeWithTag"), context), false)
	end)
end)
