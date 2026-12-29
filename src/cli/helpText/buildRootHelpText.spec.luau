local test = require("@std/test")

local buildRootHelpText = require("./buildRootHelpText")

test.suite("buildRootHelpText", function(suite)
	local output: string

	suite:beforeAll(function()
		output = buildRootHelpText({
			title = "luau-api",
			summary = "Extract public Luau APIs.",
			commands = {
				{
					name = "extract",
					description = "Extract public API JSON.",
				},
			},
		})
	end)

	suite:case("includes title, COMMANDS section, and command names", function(assert)
		assert.strContains(output, "luau-api")
		assert.strContains(output, "COMMANDS:")
		assert.strContains(output, "extract")
	end)
end)
