local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")
local fs = require("@std/fs")
local io = require("@std/io")
local path = require("@std/path")
local process = require("@std/process")

local checkChangewriteGate = require("@root/ci/checkChangewriteGate")
local diffApiSurfaces = require("@root/diff/diffApiSurfaces")
local extractApiSurface = require("@root/extract/extractApiSurface")
local extractRefApiSurface = require("@root/extract/extractRefApiSurface")
local formatMarkdownReport = require("@root/format/formatMarkdownReport")
local postPullRequestComment = require("@root/ci/postPullRequestComment")
local serializeJson = require("@root/format/serializeJson")
local types = require("@root/cli/types")
local writeFileWithParents = require("@root/cli/writeFileWithParents")

local DEFAULT_ENTRY = "src/init.luau"
local DEFAULT_CHANGES_DIR = ".changes"

local title = "diff"
local summary = "Compare the working tree's public API against a baseline git ref."

local parser = cli.parser()
parser:add("base", "option", {
	help = "Git ref to compare against. Defaults to the latest release tag",
})
parser:add("entry", "option", {
	help = "Entry module path relative to the repository root",
	default = DEFAULT_ENTRY,
})
parser:add("project", "option", {
	help = "Rojo project file relative to the repository root",
})
parser:add("defs", "option", {
	help = "Path to a Luau global definitions file for luau-lsp",
})
parser:add("cwd", "option", {
	help = "Repository root directory",
})
parser:add("gate", "flag", {
	help = "Exit with an error on breaking or unresolved value exports unless a Changewrite entry marks major or Breaking",
})
parser:add("changes-dir", "option", {
	help = "Directory containing pending Changewrite entries for --gate",
	default = DEFAULT_CHANGES_DIR,
})
parser:add("markdown-out", "option", {
	help = "Write the Markdown report to this file",
})
parser:add("json-out", "option", {
	help = "Write the JSON diff report to this file",
})
parser:add("ir-out", "option", {
	help = "Write the working tree's extracted API JSON to this file",
})
parser:add("sha", "option", {
	help = "Commit SHA to label the current ref in the report",
})
parser:add("run-url", "option", {
	help = "Link to the CI run that generated the report",
})
parser:add("repo", "option", {
	help = "GitHub repository (owner/name) for --pr",
})
parser:add("pr", "option", {
	help = "Post or update the Markdown report as a comment on this pull request",
})
parser:add("head-repo", "option", {
	help = "Pull request head repository (owner/name); skips commenting on forks",
})
parser:add("help", "flag", {
	aliases = { "h" },
	help = "Show this help message",
})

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

local function run()
	local cwdOption = parser:get("cwd")
	local repoRoot = if cwdOption then path.format(path.resolve(cwdOption)) else path.format(process.cwd())
	local baseRef = parser:get("base") or getLatestReleaseTag(repoRoot)
	local entryPath = parser:get("entry") or DEFAULT_ENTRY
	local sha = parser:get("sha")
	local currentRef = if sha then sha:sub(1, 7) else "working tree"
	local extractOptions = {
		projectFile = parser:get("project"),
		defsPath = parser:get("defs"),
	}

	io.ewrite(`[luau-api] extracting the API at {baseRef}\n`)
	local baselineSurface = extractRefApiSurface(repoRoot, baseRef, entryPath, extractOptions)

	io.ewrite("[luau-api] extracting the API in the working tree\n")
	local currentSurface = extractApiSurface(repoRoot, entryPath, currentRef, extractOptions)

	local report = diffApiSurfaces(baselineSurface, currentSurface)
	local markdown = formatMarkdownReport(report, {
		runUrl = parser:get("run-url"),
	})
	io.write(markdown)

	local markdownOut = parser:get("markdown-out")
	if markdownOut then
		writeFileWithParents(markdownOut, markdown)
	end

	local jsonOut = parser:get("json-out")
	if jsonOut then
		writeFileWithParents(jsonOut, `{serializeJson(report, true)}\n`)
	end

	local irOut = parser:get("ir-out")
	if irOut then
		writeFileWithParents(irOut, `{serializeJson(currentSurface, true)}\n`)
	end

	local pullRequest = parser:get("pr")
	if pullRequest then
		local repo = parser:get("repo")
		if not repo then
			error("--pr needs --repo to know which repository the pull request is in")
		end
		-- A pull request from a fork gets a read-only token in CI, so the comment
		-- can't be posted. CI also writes the report to the job summary.
		local headRepo = parser:get("head-repo")
		if headRepo and headRepo ~= repo then
			io.ewrite(`[luau-api] not posting the report, because the pull request comes from the fork {headRepo}\n`)
		else
			io.ewrite(`[luau-api] posting the report on {repo}#{pullRequest}\n`)
			postPullRequestComment(repo, pullRequest, markdown)
		end
	end

	if parser:has("gate") then
		local changesDirOption = parser:get("changes-dir") or DEFAULT_CHANGES_DIR
		local changesDir = if path.isAbsolute(changesDirOption)
			then changesDirOption
			else path.format(path.join(repoRoot, changesDirOption))
		local gate = checkChangewriteGate(report, readChangewriteEntries(changesDir))
		if not gate.isAllowed then
			if #gate.unresolvedValues > 0 then
				io.ewrite(
					`[luau-api] error: can't check these value exports, which resolved at {baseRef} but no longer do: {table.concat(
						gate.unresolvedValues,
						", "
					)}\n`
				)
			end
			io.ewrite(
				`[luau-api] error: breaking or unresolved changes to public value exports need a {changesDirOption} entry with bump = "major" or flags = \{ "Breaking" \}\n`
			)
			process.exit(1)
		elseif #gate.matchingEntries > 0 then
			io.ewrite(`[luau-api] breaking changes are declared by {table.concat(gate.matchingEntries, ", ")}\n`)
		end
	end
end

local command: types.Command = {
	run = run,
	title = title,
	summary = summary,
	parser = parser,
}

return command
