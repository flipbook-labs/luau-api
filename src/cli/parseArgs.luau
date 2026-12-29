export type OptionKind = "flag" | "option"

export type OptionSpec = {
	name: string,
	kind: OptionKind,
	default: string?,
	help: string,
}

export type ParsedArgs = {
	options: { [string]: string },
	flags: { [string]: boolean },
	positionals: { string },
	isHelp: boolean,
}

local function parseArgs(rawArgs: { string }, specs: { OptionSpec }): (ParsedArgs?, string?)
	local byName: { [string]: OptionSpec } = {}
	local options: { [string]: string } = {}
	local flags: { [string]: boolean } = {}
	local positionals: { string } = {}

	for _, spec in specs do
		byName[spec.name] = spec
		if spec.kind == "option" and spec.default ~= nil then
			options[spec.name] = spec.default
		end
	end

	local index = 1
	while index <= #rawArgs do
		local token = rawArgs[index]
		if token == "--help" or token == "-h" then
			return {
				options = options,
				flags = flags,
				positionals = positionals,
				isHelp = true,
			},
				nil
		end

		if token == "--" then
			for rest = index + 1, #rawArgs do
				table.insert(positionals, rawArgs[rest])
			end
			break
		end

		if token:sub(1, 2) == "--" then
			local eqPos = token:find("=", 3, true)
			local name = if eqPos then token:sub(3, eqPos - 1) else token:sub(3)
			local inlineValue = if eqPos then token:sub(eqPos + 1) else nil
			local spec = byName[name]
			if not spec then
				return nil, `Unknown option: --{name}`
			end

			if spec.kind == "flag" then
				if inlineValue ~= nil then
					return nil, `Flag --{name} does not accept a value`
				end
				flags[name] = true
			else
				if inlineValue ~= nil then
					options[name] = inlineValue
				else
					index += 1
					local nextValue = rawArgs[index]
					if nextValue == nil then
						return nil, `Missing value for option --{name}`
					end
					options[name] = nextValue
				end
			end
		else
			table.insert(positionals, token)
		end

		index += 1
	end

	return {
		options = options,
		flags = flags,
		positionals = positionals,
		isHelp = false,
	}, nil
end

return parseArgs
