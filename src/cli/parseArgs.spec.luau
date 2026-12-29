local assert = require("@std/test/assert")
local test = require("@std/test")

local parseArgs = require("./parseArgs")

local SAMPLE_SPECS: { parseArgs.OptionSpec } = {
	{
		name = "entry",
		kind = "option",
		default = "src/init.luau",
		help = "Entry module",
	},
	{
		name = "out",
		kind = "option",
		help = "Output file",
	},
	{
		name = "gate",
		kind = "flag",
		help = "Fail on breaking changes",
	},
}

test.suite("parseArgs", function(suite)
	suite:case("parses options, inline equals values, flags, and defaults", function()
		local parsed, err = parseArgs({
			"--out=api.json",
			"--gate",
			"extra",
		}, SAMPLE_SPECS)

		assert.eq(err, nil)
		assert.that(parsed ~= nil)
		if parsed then
			assert.eq(parsed.isHelp, false)
			assert.eq(parsed.options.entry, "src/init.luau")
			assert.eq(parsed.options.out, "api.json")
			assert.eq(parsed.flags.gate, true)
			assert.eq(#parsed.positionals, 1)
			assert.eq(parsed.positionals[1], "extra")
		end
	end)

	suite:case("parses space-separated option values", function()
		local parsed, err = parseArgs({
			"--entry",
			"lib/init.luau",
			"--out",
			"dist/api.json",
		}, SAMPLE_SPECS)

		assert.eq(err, nil)
		assert.that(parsed ~= nil)
		if parsed then
			assert.eq(parsed.options.entry, "lib/init.luau")
			assert.eq(parsed.options.out, "dist/api.json")
			assert.eq(parsed.flags.gate, nil)
		end
	end)

	suite:case("returns isHelp when --help or -h is passed", function()
		local longHelp, longErr = parseArgs({ "--help" }, SAMPLE_SPECS)
		assert.eq(longErr, nil)
		assert.that(longHelp ~= nil and longHelp.isHelp)

		local shortHelp, shortErr = parseArgs({ "--gate", "-h" }, SAMPLE_SPECS)
		assert.eq(shortErr, nil)
		assert.that(shortHelp ~= nil and shortHelp.isHelp)
	end)

	suite:case("returns an error for unknown options, missing option values, and flag values", function()
		local unknownParsed, unknownErr = parseArgs({ "--bogus" }, SAMPLE_SPECS)
		assert.eq(unknownParsed, nil)
		assert.strContains(unknownErr or "", "--bogus")

		local missingParsed, missingErr = parseArgs({ "--out" }, SAMPLE_SPECS)
		assert.eq(missingParsed, nil)
		assert.strContains(missingErr or "", "--out")

		local flagValueParsed, flagValueErr = parseArgs({ "--gate=true" }, SAMPLE_SPECS)
		assert.eq(flagValueParsed, nil)
		assert.strContains(flagValueErr or "", "--gate")
	end)
end)
