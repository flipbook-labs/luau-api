local BumpKind = require("@self/BumpKind")
local ChangeKind = require("@self/ChangeKind")
local ExportKind = require("@self/ExportKind")
local Severity = require("@self/Severity")
local TypePackTag = require("@self/TypePackTag")
local TypeTag = require("@self/TypeTag")
local Variance = require("@self/Variance")

export type BumpKind = BumpKind.BumpKind
export type ChangeKind = ChangeKind.ChangeKind
export type ExportKind = ExportKind.ExportKind
export type Severity = Severity.Severity
export type TypePackTag = TypePackTag.TypePackTag
export type TypeTag = TypeTag.TypeTag
export type Variance = Variance.Variance

return table.freeze({
	BumpKind = BumpKind,
	ChangeKind = ChangeKind,
	ExportKind = ExportKind,
	Severity = Severity,
	TypePackTag = TypePackTag,
	TypeTag = TypeTag,
	Variance = Variance,
})
