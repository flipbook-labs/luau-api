local diffCommand = require("@root/cli/commands/diff")
local extractCommand = require("@root/cli/commands/extract")
local helpText = require("@root/cli/helpText")
local types = require("@root/cli/types")

local title = "help"
local summary = "Show this help message."

local function run()
	helpText.printRoot({
		title = "luau-api",
		summary = "Extract public Luau APIs, doc comments, and breaking-change diffs.",
		commands = {
			{
				name = "extract",
				description = extractCommand.summary,
			},
			{
				name = "diff",
				description = diffCommand.summary,
			},
			{
				name = "help",
				description = summary,
			},
		},
	})
end

local command: types.Command = {
	run = run,
	title = title,
	summary = summary,
}

return command
