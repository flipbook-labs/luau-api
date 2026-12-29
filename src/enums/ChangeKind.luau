export type ChangeKind = "Added" | "Removed" | "Modified"

local ChangeKind = table.freeze({
	Added = "Added" :: ChangeKind,
	Removed = "Removed" :: ChangeKind,
	Modified = "Modified" :: ChangeKind,
})

return ChangeKind
