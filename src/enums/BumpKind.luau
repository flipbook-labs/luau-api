export type BumpKind = "Major" | "Minor" | "Patch" | "None"

local BumpKind = table.freeze({
	Major = "Major" :: BumpKind,
	Minor = "Minor" :: BumpKind,
	Patch = "Patch" :: BumpKind,
	None = "None" :: BumpKind,
})

return BumpKind
