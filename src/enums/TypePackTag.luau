export type TypePackTag = "Explicit" | "Variadic" | "Generic"

local TypePackTag = table.freeze({
	Explicit = "Explicit" :: TypePackTag,
	Variadic = "Variadic" :: TypePackTag,
	Generic = "Generic" :: TypePackTag,
})

return TypePackTag
