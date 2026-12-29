export type ExportKind = "Value" | "Type"

local ExportKind = table.freeze({
	Value = "Value" :: ExportKind,
	Type = "Type" :: ExportKind,
})

return ExportKind
