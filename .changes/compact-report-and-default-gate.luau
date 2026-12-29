return {
	bump = "minor",
	category = "Changes",
	kind = "diff",
	summary = "Summarize API diffs by top-level export with baseline links and gate all breaking public API changes by default.",
	body = "Exported type changes appear once on their own type, structurally identical alias renames are treated as unchanged, commit SHAs render bare for GitHub auto-linking, unchecked exports appear in one section, and breaking changes to both value and type exports are unified under `hasBreakingChanges` and gated by default in the GitHub Action.",
}
