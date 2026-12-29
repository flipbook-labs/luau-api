return {
	bump = "minor",
	category = "Changes",
	summary = "Summarize API diffs by top-level export with baseline links and gate all breaking public API changes by default.",
	body = "Exported type changes appear once on their own type, structurally identical alias renames are treated as unchanged, commit SHAs shorten to 7 characters and link to their commit, unchecked exports appear in one section, and breaking changes to both value and type exports are unified under `hasBreakingChanges` and gated by default in the GitHub Action.",
}
