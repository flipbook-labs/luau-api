export type TypeTag =
	| "Reference"
	| "Singleton"
	| "Optional"
	| "Union"
	| "Intersection"
	| "Array"
	| "Table"
	| "Function"
	| "Typeof"

local TypeTag = table.freeze({
	Reference = "Reference" :: TypeTag,
	Singleton = "Singleton" :: TypeTag,
	Optional = "Optional" :: TypeTag,
	Union = "Union" :: TypeTag,
	Intersection = "Intersection" :: TypeTag,
	Array = "Array" :: TypeTag,
	Table = "Table" :: TypeTag,
	Function = "Function" :: TypeTag,
	Typeof = "Typeof" :: TypeTag,
})

return TypeTag
