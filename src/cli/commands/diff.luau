local cli = require("@lpm/batteries@v1.0.1-nightly.20261219/cli")
local fs = require("@std/fs")
local io = require("@std/io")
local path = require("@std/path")
local process = require("@std/process")

local checkChangewriteGate = require("@root/ci/checkChangewriteGate")
local diffApiSurfaces = require("@root/diff/diffApiSurfaces")
local formatMarkdownReport = require("@root/format/formatMarkdownReport")
local logger = require("@root/cli/logger")
local parseApiSurface = require("@root/format/parseApiSurface")
local postPullRequestComment = require("@root/ci/postPullRequestComment")
local serializeJson = require("@root/format/serializeJson")
local types = require("@root/cli/types")
local writeFileWithParents = require("@root/cli/writeFileWithParents")

local DEFAULT_CHANGES_DIR = ".changes"

local title = "diff"
local summary = "Compare two extracted API JSON files and report breaking and compatible changes."

local parser = cli.parser()
parser:add("base", "positional", {
	help = "Path to the baseline API JSON file",
	required = true,
})
parser:add("current", "positional", {
	help = "Path to the current API JSON file",
	required = true,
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
	local basePath = parser:get("base") :: string
	local currentPath = parser:get("current") :: string

	local baselineSurface = parseApiSurface(fs.readFileToString(basePath))
	local currentSurface = parseApiSurface(fs.readFileToString(currentPath))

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
			logger.info(`not posting the report, because the pull request comes from the fork {headRepo}`)
		else
			logger.info(`posting the report on {repo}#{pullRequest}`)
			postPullRequestComment(repo, pullRequest, markdown)
		end
	end

	if parser:has("gate") then
		local changesDir = parser:get("changes-dir") or DEFAULT_CHANGES_DIR
		local gate = checkChangewriteGate(report, readChangewriteEntries(changesDir))
		if not gate.isAllowed then
			if #gate.unresolvedValues > 0 then
				logger.err(
					`can't check these value exports, which resolved at {report.baselineRef} but no longer do: {table.concat(
						gate.unresolvedValues,
						", "
					)}`
				)
			end
			logger.err(
				`breaking or unresolved changes to public value exports need a {changesDir} entry with bump = "major" or flags = \{ "Breaking" \}`
			)
			process.exit(1)
		elseif #gate.matchingEntries > 0 then
			logger.info(`breaking changes are declared by {table.concat(gate.matchingEntries, ", ")}`)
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
