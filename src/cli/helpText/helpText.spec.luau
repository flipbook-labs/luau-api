local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")
local test = require("@std/test")

local helpText = require("@root/cli/helpText")

local function makeParser()
	local parser = cli.parser()
	parser:add("entry", "option", {
		help = "Entry module path",
		default = "src/init.luau",
	})
	parser:add("repo", "option", {
		help = "Repository slug",
		required = true,
	})
	parser:add("help", "flag", {
		aliases = { "h" },
		help = "Show this help message",
	})
	return parser
end

test.suite("helpText.build", function(suite)
	local output: string

	suite:beforeAll(function()
		output = helpText.build(makeParser(), {
			title = "extract",
			summary = "Extract a public API.",
		})
	end)

	suite:case("includes the title and summary", function(assert)
		assert.strContains(output, "luau-api extract")
		assert.strContains(output, "Extract a public API.")
	end)

	suite:case("includes USAGE, REQUIRED, and OPTIONS sections", function(assert)
		assert.strContains(output, "USAGE:")
		assert.strContains(output, "REQUIRED:")
		assert.strContains(output, "--repo <repo>")
		assert.strContains(output, "OPTIONS:")
		assert.strContains(output, "--entry <entry>")
		assert.strContains(output, "(default: src/init.luau)")
		assert.strContains(output, "--help, -h")
	end)
end)

test.suite("helpText.buildRoot", function(suite)
	local output: string

	suite:beforeAll(function()
		output = helpText.buildRoot({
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
