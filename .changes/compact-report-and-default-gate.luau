return {
	bump = "minor",
	category = "Changes",
	kind = "diff",
	summary = "Summarize API diffs by top-level export with baseline links and gate all breaking public API changes by default.",
	body = 'Exported type changes appear once on their own type, commit SHAs render bare for GitHub auto-linking, unchecked exports appear in one section, and the GitHub Action gates both value and type exports by default unless `gate-types` is set to `"false"` or `--ignore-types` is passed to the CLI.',
}
