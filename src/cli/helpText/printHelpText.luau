local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")

local buildHelpText = require("./buildHelpText")

local function printHelpText(parser: cli.Parser, config: buildHelpText.HelpConfig)
	print(buildHelpText(parser, config))
end

return printHelpText
