local BumpKind = require("@root/enums/BumpKind")
local ChangeKind = require("@root/enums/ChangeKind")
local ExportKind = require("@root/enums/ExportKind")
local Severity = require("@root/enums/Severity")
local TypePackTag = require("@root/enums/TypePackTag")
local TypeTag = require("@root/enums/TypeTag")
local Variance = require("@root/enums/Variance")

export type Severity = Severity.Severity
export type BumpKind = BumpKind.BumpKind
export type ChangeKind = ChangeKind.ChangeKind
export type ExportKind = ExportKind.ExportKind
export type TypeTag = TypeTag.TypeTag
export type TypePackTag = TypePackTag.TypePackTag
export type Variance = Variance.Variance

--[[
	While two types are compared, each generic parameter is named after its
	position, and `displayName` keeps the name from the source. See
	`canonicalizeGenerics`.
]]
export type GenericParam = {
	name: string,
	displayName: string?,
	isPack: boolean,
	default: TypeExpr?,
}

export type FunctionParam = {
	name: string?,
	type: TypeExpr,
}

export type TableProperty = {
	name: string,
	access: string?,
	type: TypeExpr,
}

export type TableIndexer = {
	access: string?,
	key: TypeExpr,
	value: TypeExpr,
}

export type TypePackExpr = {
	tag: TypePackTag,
	types: { TypeExpr }?,
	tail: TypePackExpr?,
	type: TypeExpr?,
	name: string?,
	-- See `GenericParam`.
	displayName: string?,
}

export type TypeExpr = {
	tag: TypeTag,
	prefix: string?,
	name: string?,
	-- See `GenericParam`.
	displayName: string?,
	parameters: { TypeExpr }?,
	value: (string | boolean)?,
	inner: TypeExpr?,
	access: string?,
	members: { TypeExpr }?,
	properties: { [string]: TableProperty }?,
	indexer: TableIndexer?,
	generics: { GenericParam }?,
	params: { FunctionParam }?,
	vararg: TypePackExpr?,
	returns: TypePackExpr?,
	raw: string?,
}

export type SourceLocation = {
	file: string,
	line: number,
}

export type DocTag = {
	name: string,
	value: string,
}

export type DocComment = {
	description: string,
	summary: string?,
	tags: { DocTag },
	deprecated: string?,
	since: string?,
}

export type ExtractedExportDocs = {
	doc: DocComment?,
	location: SourceLocation?,
	category: string?,
}

export type ExtractedDocs = {
	moduleDoc: DocComment?,
	categoryOrder: { string },
	values: { [string]: ExtractedExportDocs },
	types: { [string]: ExtractedExportDocs },
}

export type ValueExport = {
	name: string,
	type: TypeExpr,
	signature: string,
	declaration: string?,
	doc: DocComment?,
	location: SourceLocation?,
	category: string?,
}

export type TypeExport = {
	name: string,
	generics: { GenericParam },
	type: TypeExpr,
	signature: string,
	declaration: string?,
	doc: DocComment?,
	location: SourceLocation?,
}

--[[
	A warning with an `exportKind` is about exports whose type couldn't be worked
	out, and the diff leaves those exports out. `exportName` says which one. Without
	a name, the warning covers every export of that kind.
]]
export type ApiWarning = {
	exportKind: ExportKind?,
	exportName: string?,
	message: string,
}

export type ApiSurface = {
	schemaVersion: number,
	entryModule: string,
	ref: string?,
	doc: DocComment?,
	categoryOrder: { string }?,
	values: { [string]: ValueExport },
	types: { [string]: TypeExport },
	warnings: { ApiWarning },
}

--[[
	`path` says which part of an export changed. A bare name is the export itself.
	`render(story)` is the `story` parameter of `render`, and `render()` is what it
	returns, or `render()#2` for one of several return values. `render(...)` and
	`render()...` are the variadic parameters and return values. `Story.name` is a
	property, `Stories[]` is what an array or map holds, and `Story<T>` is a generic
	parameter.
]]
export type ApiChange = {
	exportKind: ExportKind,
	changeKind: ChangeKind,
	severity: Severity,
	exportName: string?,
	path: string,
	message: string,
	before: string?,
	after: string?,
	-- Baseline definition location, or the new definition location for an added export.
	location: SourceLocation?,
	-- The whole export as Luau source. Only an export that was added or removed
	-- outright has one.
	declaration: string?,
}

export type ExportRef = {
	exportKind: ExportKind,
	name: string,
}

export type ApiDiffReport = {
	schemaVersion: number,
	baselineRef: string,
	currentRef: string,
	entryModule: string,
	recommendedBump: BumpKind,
	hasBreakingChanges: boolean,
	hasBreakingTypeChanges: boolean,
	changes: { ApiChange },
	-- Exports whose type luau-lsp could work out in the baseline but not in the
	-- working tree. They aren't in `changes`, because there's no type to compare,
	-- but any of them could hide a breaking change.
	noLongerResolved: { ExportRef },
	warnings: { ApiWarning },
}

export type ExtractOptions = {
	sourcemapPath: string?,
	defsPath: string?,
	settingsPath: string?,
	platform: string?,
}

export type TypeofResolver = (modulePath: string, expression: string) -> TypeExpr?

export type SourceLookup = {
	readFile: (filePath: string) -> string?,
	resolveModule: (specifier: string, fromPath: string) -> string?,
	resolveTypeof: TypeofResolver?,
}

return table.freeze({})
