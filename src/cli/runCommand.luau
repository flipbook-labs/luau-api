local process = require("@std/process")
local richterm = require("@lpm/batteries@v1.0.1-nightly.20261219/richterm")

local printHelpText = require("@root/cli/helpText/printHelpText")
local types = require("@root/cli/types")

-- Parse a command's args, then run it. Handles `--help` and parse errors
-- uniformly across every command.
local function runCommand(command: types.Command, args: { string })
	if command.parser then
		local ok, err = pcall(command.parser.parse, command.parser, args)

		if command.parser:has("help") then
			printHelpText(command.parser, {
				title = command.title,
				summary = command.summary,
			})
			process.exit(0)
		end

		if not ok then
			local errText = `{err}`
			local message = errText:match(":%d+: (.+)$") or errText
			print(richterm.red(`Error: {message}`))
			print()
			printHelpText(command.parser, {
				title = command.title,
				summary = command.summary,
			})
			process.exit(1)
		end
	end

	command.run(args)
end

return runCommand
