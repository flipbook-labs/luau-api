local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")
local test = require("@std/test")

local buildHelpText = require("./buildHelpText")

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

test.suite("buildHelpText", function(suite)
	local output: string

	suite:beforeAll(function()
		output = buildHelpText(makeParser(), {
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
