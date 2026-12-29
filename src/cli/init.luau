local fs = require("@std/fs")
local io = require("@std/io")
local path = require("@std/path")
local process = require("@std/process")

local checkChangewriteGate = require("./checkChangewriteGate")
local diffApiSurfaces = require("./diffApiSurfaces")
local extractApiSurface = require("./extractApiSurface")
local extractRefApiSurface = require("./extractRefApiSurface")
local formatMarkdownReport = require("./formatMarkdownReport")
local parseArgs = require("@self/parseArgs")
local postPullRequestComment = require("./postPullRequestComment")
local serializeJson = require("./serializeJson")
local types = require("./types")

local DEFAULT_ENTRY = "src/init.luau"
local DEFAULT_CHANGES_DIR = ".changes"

local EXTRACT_SPECS: { parseArgs.OptionSpec } = {
	{
		name = "entry",
		kind = "option",
		default = DEFAULT_ENTRY,
		help = "Entry module path relative to the repository root",
	},
	{
		name = "out",
		kind = "option",
		help = "Write the extracted API JSON to this file instead of stdout",
	},
	{
		name = "ref",
		kind = "option",
		default = "working tree",
		help = "Ref label stored in the extracted API JSON",
	},
	{
		name = "project",
		kind = "option",
		help = "Rojo project file relative to the repository root",
	},
	{
		name = "defs",
		kind = "option",
		help = "Path to a Luau global definitions file for luau-lsp",
	},
	{
		name = "cwd",
		kind = "option",
		help = "Repository root directory (defaults to the current directory)",
	},
}

local DIFF_SPECS: { parseArgs.OptionSpec } = {
	{
		name = "base",
		kind = "option",
		help = "Git ref to compare against (defaults to the latest release tag)",
	},
	{
		name = "entry",
		kind = "option",
		default = DEFAULT_ENTRY,
		help = "Entry module path relative to the repository root",
	},
	{
		name = "project",
		kind = "option",
		help = "Rojo project file relative to the repository root",
	},
	{
		name = "defs",
		kind = "option",
		help = "Path to a Luau global definitions file for luau-lsp",
	},
	{
		name = "cwd",
		kind = "option",
		help = "Repository root directory (defaults to the current directory)",
	},
	{
		name = "gate",
		kind = "flag",
		help = "Exit with status 1 on breaking or unresolved value export changes unless a Changewrite entry marks major or Breaking",
	},
	{
		name = "changes-dir",
		kind = "option",
		default = DEFAULT_CHANGES_DIR,
		help = "Directory containing pending Changewrite entries for --gate",
	},
	{
		name = "markdown-out",
		kind = "option",
		help = "Write the Markdown report to this file",
	},
	{
		name = "json-out",
		kind = "option",
		help = "Write the JSON diff report to this file",
	},
	{
		name = "ir-out",
		kind = "option",
		help = "Write the working tree's extracted API JSON to this file",
	},
	{
		name = "sha",
		kind = "option",
		help = "Commit SHA to label the current ref in the report",
	},
	{
		name = "run-url",
		kind = "option",
		help = "Link to the CI run that generated the report",
	},
	{
		name = "repo",
		kind = "option",
		help = "GitHub repository (owner/name) for --pr",
	},
	{
		name = "pr",
		kind = "option",
		help = "Post or update the Markdown report as a comment on this pull request",
	},
	{
		name = "head-repo",
		kind = "option",
		help = "PR head repository (owner/name); skips commenting on forks",
	},
}

local function logInfo(message: string)
	io.ewrite(`[luau-api] {message}\n`)
end

local function logError(message: string)
	io.ewrite(`[luau-api] error: {message}\n`)
end

local function formatCommandHelp(name: string, summary: string, specs: { parseArgs.OptionSpec }): string
	local lines = {
		`Usage: luau-api {name} [options]`,
		"",
		summary,
		"",
		"Options:",
	}
	for _, spec in specs do
		local label = if spec.kind == "flag" then `--{spec.name}` else `--{spec.name} <value>`
		local defaultNote = if spec.default then ` (default: {spec.default})` else ""
		table.insert(lines, `  {label}  {spec.help}{defaultNote}`)
	end
	table.insert(lines, "  --help, -h  Show this help message")
	return table.concat(lines, "\n") .. "\n"
end

local function formatTopHelp(): string
	return table.concat({
		"Usage: luau-api <command> [options]",
		"",
		"Commands:",
		"  extract  Extract a package's public API surface, types, and doc comments to JSON",
		"  diff     Compare the working tree's public API against a baseline git ref",
		"  help     Show help for a command",
		"",
		"Run `luau-api <command> --help` for command options.",
	}, "\n") .. "\n"
end

local function writeFileWithParents(filePath: string, content: string)
	local dir = path.dirname(filePath)
	if dir and path.format(dir) ~= "" and path.format(dir) ~= "." then
		fs.createDirectory(dir, {
			makeParents = true,
		})
	end
	fs.writeStringToFile(filePath, content)
end

local function resolveRepoRoot(cwdOption: string?): string
	if cwdOption then
		return path.format(path.resolve(cwdOption))
	end
	return path.format(process.cwd())
end

local function getLatestReleaseTag(repoRoot: string): string
	local result = process.run({
		"git",
		"describe",
		"--tags",
		"--abbrev=0",
	}, {
		cwd = repoRoot,
	})
	if not result.ok then
		error(`Could not find a release tag to compare against: {result.stderr}`)
	end
	return result.stdout:match("^%s*(.-)%s*$") or result.stdout
end

local function readChangewriteEntries(changesDir: string): { [string]: string }
	local entries: { [string]: string } = {}
	if not fs.exists(changesDir) then
		return entries
	end

	for _, entry in fs.listDirectory(changesDir) do
		if entry.type == "file" then
			entries[entry.name] = fs.readFileToString(path.join(changesDir, entry.name))
		end
	end
	return entries
end

local function runExtract(rawArgs: { string })
	local parsed, err = parseArgs(rawArgs, EXTRACT_SPECS)
	if err or not parsed then
		logError(err or "Failed to parse arguments")
		io.ewrite(formatCommandHelp("extract", "Extract a package's public API surface to JSON.", EXTRACT_SPECS))
		process.exit(1)
		return
	end

	if parsed.isHelp then
		io.write(formatCommandHelp("extract", "Extract a package's public API surface to JSON.", EXTRACT_SPECS))
		return
	end

	local repoRoot = resolveRepoRoot(parsed.options.cwd)
	local entryPath = parsed.options.entry or DEFAULT_ENTRY
	local refLabel = parsed.options.ref or "working tree"
	local extractOptions: types.ExtractOptions = {
		projectFile = parsed.options.project,
		defsPath = parsed.options.defs,
	}

	logInfo(`extracting public API from {entryPath}`)
	local surface = extractApiSurface(repoRoot, entryPath, refLabel, extractOptions)
	local jsonOutput = `{serializeJson(surface, true)}\n`

	local outPath = parsed.options.out
	if outPath then
		writeFileWithParents(outPath, jsonOutput)
		logInfo(`wrote API JSON to {outPath}`)
	else
		io.write(jsonOutput)
	end
end

local function runDiff(rawArgs: { string })
	local parsed, err = parseArgs(rawArgs, DIFF_SPECS)
	if err or not parsed then
		logError(err or "Failed to parse arguments")
		io.ewrite(
			formatCommandHelp("diff", "Compare the working tree's public API against a baseline git ref.", DIFF_SPECS)
		)
		process.exit(1)
		return
	end

	if parsed.isHelp then
		io.write(
			formatCommandHelp("diff", "Compare the working tree's public API against a baseline git ref.", DIFF_SPECS)
		)
		return
	end

	local repoRoot = resolveRepoRoot(parsed.options.cwd)
	local baseRef = parsed.options.base or getLatestReleaseTag(repoRoot)
	local entryPath = parsed.options.entry or DEFAULT_ENTRY
	local sha = parsed.options.sha
	local currentRef = if sha then sha:sub(1, 7) else "working tree"
	local extractOptions: types.ExtractOptions = {
		projectFile = parsed.options.project,
		defsPath = parsed.options.defs,
	}

	logInfo(`extracting the API at {baseRef}`)
	local baselineSurface = extractRefApiSurface(repoRoot, baseRef, entryPath, extractOptions)

	logInfo("extracting the API in the working tree")
	local currentSurface = extractApiSurface(repoRoot, entryPath, currentRef, extractOptions)

	local report = diffApiSurfaces(baselineSurface, currentSurface)
	local markdown = formatMarkdownReport(report, {
		runUrl = parsed.options["run-url"],
	})
	io.write(markdown)

	local markdownOut = parsed.options["markdown-out"]
	if markdownOut then
		writeFileWithParents(markdownOut, markdown)
	end

	local jsonOut = parsed.options["json-out"]
	if jsonOut then
		writeFileWithParents(jsonOut, `{serializeJson(report, true)}\n`)
	end

	local irOut = parsed.options["ir-out"]
	if irOut then
		writeFileWithParents(irOut, `{serializeJson(currentSurface, true)}\n`)
	end

	local pullRequest = parsed.options.pr
	if pullRequest then
		local repo = parsed.options.repo
		if not repo then
			error("--pr needs --repo to know which repository the pull request is in")
		end
		-- A pull request from a fork gets a read-only token in CI, so the comment
		-- can't be posted. CI also writes the report to the job summary.
		local headRepo = parsed.options["head-repo"]
		if headRepo and headRepo ~= repo then
			logInfo(`not posting the report, because the pull request comes from the fork {headRepo}`)
		else
			logInfo(`posting the report on {repo}#{pullRequest}`)
			postPullRequestComment(repo, pullRequest, markdown)
		end
	end

	if parsed.flags.gate then
		local changesDirOption = parsed.options["changes-dir"] or DEFAULT_CHANGES_DIR
		local changesDir = if path.isAbsolute(changesDirOption)
			then changesDirOption
			else path.format(path.join(repoRoot, changesDirOption))
		local gate = checkChangewriteGate(report, readChangewriteEntries(changesDir))
		if not gate.isAllowed then
			if #gate.unresolvedValues > 0 then
				logError(
					`can't check these value exports, which resolved at {baseRef} but no longer do: {table.concat(
						gate.unresolvedValues,
						", "
					)}`
				)
			end
			logError(
				`breaking or unresolved changes to public value exports need a {changesDirOption} entry with bump = "major" or flags = \{ "Breaking" \}`
			)
			process.exit(1)
		elseif #gate.matchingEntries > 0 then
			logInfo(`breaking changes are declared by {table.concat(gate.matchingEntries, ", ")}`)
		end
	end
end

local function runCli(rawArgs: { string })
	local subcommand = rawArgs[1]
	if not subcommand or subcommand == "--help" or subcommand == "-h" then
		io.write(formatTopHelp())
		return
	end

	local subArgs: { string } = {}
	table.move(rawArgs, 2, #rawArgs, 1, subArgs)

	if subcommand == "help" then
		local topic = subArgs[1]
		if topic == "extract" then
			io.write(formatCommandHelp("extract", "Extract a package's public API surface to JSON.", EXTRACT_SPECS))
		elseif topic == "diff" then
			io.write(
				formatCommandHelp(
					"diff",
					"Compare the working tree's public API against a baseline git ref.",
					DIFF_SPECS
				)
			)
		else
			io.write(formatTopHelp())
		end
		return
	elseif subcommand == "extract" then
		runExtract(subArgs)
		return
	elseif subcommand == "diff" then
		runDiff(subArgs)
		return
	end

	logError(`Unknown command: {subcommand}`)
	io.ewrite(formatTopHelp())
	process.exit(1)
end

return runCli
