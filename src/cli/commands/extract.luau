local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")
local io = require("@std/io")
local path = require("@std/path")
local process = require("@std/process")

local extractApiSurface = require("@root/extract/extractApiSurface")
local logger = require("@root/cli/logger")
local serializeJson = require("@root/format/serializeJson")
local types = require("@root/cli/types")
local writeFileWithParents = require("@root/cli/writeFileWithParents")

local DEFAULT_ENTRY = "src/init.luau"

local title = "extract"
local summary = "Extract a package's public API surface, types, and doc comments to JSON."

local parser = cli.parser()
parser:add("entry", "option", {
	help = "Entry module path relative to the repository root",
	default = DEFAULT_ENTRY,
})
parser:add("out", "option", {
	help = "Write the extracted API JSON to this file instead of stdout",
})
parser:add("ref", "option", {
	help = "Ref label stored in the extracted API JSON",
	default = "working tree",
})
parser:add("sourcemap", "option", {
	help = "Path to an existing Rojo sourcemap JSON file",
})
parser:add("defs", "option", {
	help = "Path to a Luau global definitions file for luau-lsp",
})
parser:add("settings", "option", {
	help = "Path to a luau-lsp settings JSON file",
})
parser:add("platform", "option", {
	help = "Luau platform passed to luau-lsp (standard or roblox)",
})
parser:add("cwd", "option", {
	help = "Repository root directory",
})
parser:add("help", "flag", {
	aliases = { "h" },
	help = "Show this help message",
})

local function run()
	local cwdOption = parser:get("cwd")
	local repoRoot = if cwdOption then path.format(path.resolve(cwdOption)) else path.format(process.cwd())
	local entryPath = parser:get("entry") or DEFAULT_ENTRY
	local refLabel = parser:get("ref") or "working tree"

	logger.info(`extracting public API from {entryPath}`)
	local surface = extractApiSurface(repoRoot, entryPath, refLabel, {
		sourcemapPath = parser:get("sourcemap"),
		defsPath = parser:get("defs"),
		settingsPath = parser:get("settings"),
		platform = parser:get("platform"),
	})
	local jsonOutput = `{serializeJson(surface, true)}\n`

	local outPath = parser:get("out")
	if outPath then
		writeFileWithParents(outPath, jsonOutput)
		logger.info(`wrote API JSON to {outPath}`)
	else
		io.write(jsonOutput)
	end
end

local command: types.Command = {
	run = run,
	title = title,
	summary = summary,
	parser = parser,
}

return command
