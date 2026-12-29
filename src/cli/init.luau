local process = require("@std/process")
local richterm = require("@lpm/batteries@v1.0.1-nightly.20261219/richterm")

local diffCommand = require("@self/commands/diff")
local extractCommand = require("@self/commands/extract")
local helpCommand = require("@self/commands/help")
local runCommand = require("@self/runCommand")
local types = require("@self/types")

-- Find the command word in `args` and its index. Flags (leading `-`) are
-- skipped; the first non-flag token is the command. Index 1 is the program
-- name, so the scan starts at 2.
local function findSubcommand(args: { string }): (string?, number?)
	local i = 2
	while i <= #args do
		local arg = args[i]
		if arg:sub(1, 2) == "--" then
			i += 2
		elseif arg:sub(1, 1) == "-" then
			i += 1
		else
			return arg, i
		end
	end
	return nil, nil
end

local availableCommands: { [string]: types.Command } = {
	extract = extractCommand,
	diff = diffCommand,
	help = helpCommand,
}

local function run(args: { string })
	local subcommand, index = findSubcommand(args)
	if subcommand and not availableCommands[subcommand] then
		print(richterm.red(`Error: Unknown command: {subcommand}`))
		print()
		runCommand(helpCommand, {})
		process.exit(1)
	end

	local command: types.Command = (subcommand and availableCommands[subcommand]) or availableCommands.help

	-- Hand the command only the args after its name so its parser sees a clean
	-- argument list.
	local subArgs = if index then table.move(args, index + 1, #args, 1, {}) else {}

	runCommand(command, subArgs)
end

return {
	run = run,
}
