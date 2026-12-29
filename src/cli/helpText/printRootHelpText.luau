local buildRootHelpText = require("./buildRootHelpText")

local function printRootHelpText(config: buildRootHelpText.RootConfig)
	print(buildRootHelpText(config))
end

return printRootHelpText
