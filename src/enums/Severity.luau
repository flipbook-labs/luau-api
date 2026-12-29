export type Severity = "Breaking" | "Additive" | "NonBreaking"

local Severity = table.freeze({
	Breaking = "Breaking" :: Severity,
	Additive = "Additive" :: Severity,
	NonBreaking = "NonBreaking" :: Severity,
})

return Severity
