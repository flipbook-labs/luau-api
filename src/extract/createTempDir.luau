local fs = require("@std/fs")
local path = require("@std/path")
local system = require("@std/system")

local counter = 0

local function createTempDir(prefix: string): string
	local base = path.join(system.tmpdir(), "luau-api")
	for _ = 1, 64 do
		counter += 1
		local rawSuffix = `{os.clock()}-{counter}-{math.random(100000, 999999)}`
		local suffix = rawSuffix:gsub("%.", "")
		local candidate = path.join(base, `{prefix}-{suffix}`)
		if not fs.exists(candidate) then
			fs.createDirectory(candidate, {
				makeParents = true,
			})
			return path.format(candidate)
		end
	end
	error(`Failed to create temporary directory for {prefix}`)
end

return createTempDir
