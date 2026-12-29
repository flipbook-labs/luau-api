local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")

local PROGRAM_NAME = "luau-api"
local FLAG_COLUMN_WIDTH = 26

export type HelpConfig = {
	title: string,
	summary: string?,
}

type FormatOptions = {
	help: string?,
	aliases: { string }?,
	default: string?,
}

type ArgData = {
	name: string,
	kind: string,
	options: {
		help: string?,
		aliases: { string }?,
		default: string?,
		required: boolean?,
		hidden: boolean?,
	},
}

local function formatFlagPart(name: string, kind: string, aliases: { string }?): string
	if kind == "option" then
		return `--{name} <{name}>`
	end

	local aliasPart = ""
	if aliases and #aliases > 0 then
		aliasPart = `, -{table.concat(aliases :: { string }, ", -")}`
	end
	return `--{name}{aliasPart}`
end

local function formatHelpSuffix(help: string?, default: string?): string
	local parts: { string } = {}
	if help and help ~= "" then
		table.insert(parts, help)
	end
	if default then
		table.insert(parts, `(default: {default})`)
	end
	return table.concat(parts, " ")
end

local function formatArgLine(name: string, kind: string, options: FormatOptions): string
	local flagPart = formatFlagPart(name, kind, options.aliases)
	local padding = math.max(1, FLAG_COLUMN_WIDTH - #flagPart)
	local helpPart = formatHelpSuffix(options.help, options.default)
	return `  {flagPart}{string.rep(" ", padding)}{helpPart}`
end

local function formatPositionalLine(name: string, options: FormatOptions): string
	local namePart = `<{name}>`
	local padding = math.max(1, FLAG_COLUMN_WIDTH - #namePart)
	local helpPart = formatHelpSuffix(options.help, options.default)
	return `  {namePart}{string.rep(" ", padding)}{helpPart}`
end

local function appendSection(lines: { string }, heading: string, bodyLines: { string })
	table.insert(lines, `{heading}:`)
	for _, line in bodyLines do
		table.insert(lines, line)
	end
	table.insert(lines, "")
end

local function collectArgLines(parser: cli.Parser): ({ string }, { string }, { string })
	local argumentLines: { string } = {}
	local requiredLines: { string } = {}
	local optionLines: { string } = {}

	for _, argument in parser.arguments :: { ArgData } do
		if argument.options.hidden then
			continue
		end
		if argument.kind == "positional" then
			table.insert(argumentLines, formatPositionalLine(argument.name, argument.options))
			continue
		end
		if argument.kind == "variadic" then
			continue
		end

		local line = formatArgLine(argument.name, argument.kind, argument.options)
		if argument.options.required then
			table.insert(requiredLines, line)
		else
			table.insert(optionLines, line)
		end
	end

	return argumentLines, requiredLines, optionLines
end

local function buildHelpText(parser: cli.Parser, config: HelpConfig): string
	local title = `{PROGRAM_NAME} {config.title}`
	local lines: { string } = { title }

	if config.summary then
		table.insert(lines, config.summary)
	end

	table.insert(lines, "")
	table.insert(lines, "USAGE:")
	table.insert(lines, `  {parser:usage(title)}`)
	table.insert(lines, "")

	local argumentLines, requiredLines, optionLines = collectArgLines(parser)

	if #argumentLines > 0 then
		appendSection(lines, "ARGUMENTS", argumentLines)
	end

	if #requiredLines > 0 then
		appendSection(lines, "REQUIRED", requiredLines)
	end

	if #optionLines > 0 then
		appendSection(lines, "OPTIONS", optionLines)
	end

	if lines[#lines] == "" then
		table.remove(lines, #lines)
	end

	return table.concat(lines, "\n")
end

return buildHelpText
