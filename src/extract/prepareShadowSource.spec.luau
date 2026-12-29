local assert = require("@std/test/assert")
local test = require("@std/test")

local prepareShadowSource = require("./prepareShadowSource")

test.suite("prepareShadowSource", function(suite)
	suite:case("comments out typeof export aliases and rewrites relative requires", function()
		local source = [[
local Base = require("./Base")
local Shared = require("../shared/Types")
local Child = require("@self/Child")
local External = require("@pkg/GreenTea")

local Schema = Base.extend(Shared, Child, External)
export type Schema = typeof(Schema)

return Schema
]]

		local result = prepareShadowSource(source, "/repo/src/controls/Schema.luau", "/repo", "__luau_api_repo")

		assert.strContains(result, 'require("@__luau_api_repo/src/controls/Base")')
		assert.strContains(result, 'require("@__luau_api_repo/src/shared/Types")')
		assert.strContains(result, 'require("@__luau_api_repo/src/controls/Schema/Child")')
		assert.strContains(result, 'require("@pkg/GreenTea")')
		assert.strContains(result, "-- export type Schema = typeof(Schema)")
	end)

	suite:case("resolves @self and ./ relative to init.luau directory semantics", function()
		local source = [[
local Sub = require("@self/Sub")
local Sibling = require("./Sibling")
]]

		local result = prepareShadowSource(source, "/repo/src/controls/init.luau", "/repo", "__luau_api_repo")

		assert.strContains(result, 'require("@__luau_api_repo/src/controls/Sub")')
		assert.strContains(result, 'require("@__luau_api_repo/src/Sibling")')
	end)
end)
