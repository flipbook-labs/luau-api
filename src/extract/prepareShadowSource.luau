local path = require("@std/path")

local function resolveRelativeBase(modulePath: string, specifier: string): (string?, string?)
	local moduleDir = path.dirname(modulePath)
	local fileName = path.basename(modulePath)
	local isInit = fileName == "init.luau"

	if specifier:sub(1, 6) == "@self/" then
		local stem = (fileName or ""):gsub("%.luau$", "")
		local baseDir = if isInit then path.format(moduleDir) else path.format(path.join(moduleDir, stem))
		return baseDir, specifier:sub(7)
	elseif specifier:sub(1, 2) == "./" or specifier:sub(1, 3) == "../" then
		local baseDir = if isInit then path.format(path.dirname(moduleDir)) else path.format(moduleDir)
		return baseDir, specifier
	end

	return nil, nil
end

local function rewriteRequireSpecifier(
	specifier: string,
	modulePath: string,
	repoDir: string,
	probeRepoAlias: string
): string
	local baseDir, rest = resolveRelativeBase(modulePath, specifier)
	if not baseDir or not rest then
		return specifier
	end

	local resolved = path.format(path.normalize(path.join(baseDir, rest)))
	local repoPrefix = `{repoDir}/`
	if resolved:sub(1, #repoPrefix) == repoPrefix then
		return `@{probeRepoAlias}/{resolved:sub(#repoPrefix + 1)}`
	end
	if resolved == repoDir then
		return `@{probeRepoAlias}/init`
	end
	return specifier
end

--[[
	Prepares a module copy for `luau-lsp --annotate` typeof resolution:
	1. Comments out `export type X = typeof(...)` so luau-lsp prints the local's
	   full structural type instead of collapsing it behind the alias name.
	2. Rewrites `./`, `../`, and `@self/` string requires to the temporary repo
	   alias so sibling and parent requires still resolve from `tmpDir`.
]]
local function prepareShadowSource(source: string, modulePath: string, repoDir: string, probeRepoAlias: string): string
	local lines = source:split("\n")
	for index, line in lines do
		if line:match("^%s*export%s+type%s+[%a_][%w_]*%s*=%s*typeof%s*%(") then
			lines[index] = `-- {line}`
		elseif not line:match("^%s*%-%-") then
			local rewrittenLine = line:gsub("require%(%s*[\"'][^\"']+[\"']%s*%)", function(callText: string): string
				local leadingSpace, quote, specifier, trailingSpace =
					callText:match("^require%((%s*)([\"'])([^\"']+)%2(%s*)%)$")
				if not specifier or not quote then
					return callText
				end
				local rewritten = rewriteRequireSpecifier(specifier, modulePath, repoDir, probeRepoAlias)
				return `require({leadingSpace or ""}{quote}{rewritten}{quote}{trailingSpace or ""})`
			end)
			lines[index] = rewrittenLine
		end
	end
	return table.concat(lines, "\n")
end

return prepareShadowSource
