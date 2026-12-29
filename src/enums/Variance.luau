export type Variance = "Covariant" | "Contravariant" | "Invariant"

local Variance = table.freeze({
	Covariant = "Covariant" :: Variance,
	Contravariant = "Contravariant" :: Variance,
	Invariant = "Invariant" :: Variance,
})

return Variance
