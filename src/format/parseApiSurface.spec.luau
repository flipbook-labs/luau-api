local assert = require("@std/test/assert")
local test = require("@std/test")

local TypePackTag = require("@root/enums/TypePackTag")
local TypeTag = require("@root/enums/TypeTag")
local diffApiSurfaces = require("@root/diff/diffApiSurfaces")
local parseApiSurface = require("./parseApiSurface")
local serializeJson = require("./serializeJson")
local types = require("@root/types")

test.suite("parseApiSurface", function(suite)
	suite:case("round-trips an ApiSurface through JSON without introducing spurious diffs", function()
		local original: types.ApiSurface = {
			schemaVersion = 1,
			entryModule = "src/init.luau",
			ref = "v1.0.0",
			values = {
				greet = {
					name = "greet",
					signature = "(name: string) -> ()",
					type = {
						tag = TypeTag.Function,
						params = {
							{
								name = "name",
								type = {
									tag = TypeTag.Reference,
									name = "string",
								},
							},
						},
						returns = {
							tag = TypePackTag.Explicit,
							types = {},
						},
					},
				},
			},
			types = {
				Options = {
					name = "Options",
					generics = {},
					signature = "{ verbose: boolean? }",
					type = {
						tag = TypeTag.Table,
						properties = {
							verbose = {
								name = "verbose",
								type = {
									tag = TypeTag.Optional,
									inner = {
										tag = TypeTag.Reference,
										name = "boolean",
									},
								},
							},
						},
					},
				},
			},
			warnings = {},
		}

		local decoded = parseApiSurface(serializeJson(original, true))
		local report = diffApiSurfaces(original, decoded)

		assert.eq(#report.changes, 0)
		assert.eq(#report.noLongerResolved, 0)
		assert.eq(report.hasBreakingChanges, false)
	end)

	suite:case("rejects JSON missing required ApiSurface fields", function()
		local ok, err = pcall(parseApiSurface, '{"schemaVersion":1}')
		assert.eq(ok, false)
		assert.strContains(`{err}`, "entryModule")
	end)
end)
