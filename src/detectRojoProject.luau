local fs = require("@std/fs")
local path = require("@std/path")

local DEFAULT_PROJECT_FILES = {
	"build.project.json",
	"default.project.json",
}

local function detectRojoProject(repoDir: string, explicitProject: string?): string?
	if explicitProject then
		local fullPath = path.format(path.join(repoDir, explicitProject))
		if not fs.exists(fullPath) then
			error(`Rojo project file not found: {explicitProject}`)
		end
		return explicitProject
	end

	for _, candidate in DEFAULT_PROJECT_FILES do
		if fs.exists(path.join(repoDir, candidate)) then
			return candidate
		end
	end

	return nil
end

return detectRojoProject
