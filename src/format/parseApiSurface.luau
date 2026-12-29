local json = require("@std/json")

local types = require("@root/types")

-- `@std/json.deserialize` tags every decoded object with a private userdata
-- key (`object_key`) and decodes `null` as `json.null`. Strip both so callers
-- iterating tables with `pairs` only see string/number keys and real `nil`s.
local function stripJsonSentinels(value: unknown): unknown
	if value == json.null then
		return nil
	end
	if typeof(value) ~= "table" then
		return value
	end

	local cleaned: { [unknown]: unknown } = {}
	for key, item in value :: { [unknown]: unknown } do
		if typeof(key) == "string" or typeof(key) == "number" then
			cleaned[key] = stripJsonSentinels(item)
		end
	end
	return cleaned
end

local function parseApiSurface(source: string): types.ApiSurface
	local decoded = stripJsonSentinels(json.deserialize(source))
	if typeof(decoded) ~= "table" then
		error("Expected API snapshot JSON to be an object")
	end

	local surface = decoded :: { [string]: unknown }
	if typeof(surface.schemaVersion) ~= "number" then
		error("API snapshot JSON is missing numeric field `schemaVersion`")
	end
	if typeof(surface.entryModule) ~= "string" then
		error("API snapshot JSON is missing string field `entryModule`")
	end
	if typeof(surface.values) ~= "table" then
		error("API snapshot JSON is missing object field `values`")
	end
	if typeof(surface.types) ~= "table" then
		error("API snapshot JSON is missing object field `types`")
	end
	if typeof(surface.warnings) ~= "table" then
		error("API snapshot JSON is missing array field `warnings`")
	end

	return decoded :: types.ApiSurface
end

return parseApiSurface
