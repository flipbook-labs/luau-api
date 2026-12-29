local fs = require("@std/fs")
local path = require("@std/path")

local function writeFileWithParents(filePath: string, content: string)
	local dir = path.dirname(filePath)
	local formattedDir = if dir then path.format(dir) else ""
	if dir and formattedDir ~= "" and formattedDir ~= "." then
		fs.createDirectory(dir, {
			makeParents = true,
		})
	end
	fs.writeStringToFile(filePath, content)
end

return writeFileWithParents
