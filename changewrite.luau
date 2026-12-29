return {
	categories = { "Features", "Changes", "Fixes", "Dependencies", "Internal" },
	collapsed = { "Dependencies", "Internal" },
	version = {
		current = "0.1.0",
		mirror = {
			{ file = "pkg.luau" },
			{ file = "README.md", pattern = '%- uses: flipbook%-labs/luau%-api@v([%d%.]+)' },
			{ file = "README.md", pattern = 'rev = "v([%d%.]+)"' },
			{ file = "README.md", pattern = '    %- uses: flipbook%-labs/luau%-api@v([%d%.]+)' },
			{ file = "README.md", pattern = '%.lpm/luau%-api@v([%d%.]+)/cli%.luau extract' },
			{ file = "README.md", pattern = '%.lpm/luau%-api@v([%d%.]+)/cli%.luau diff' },
			{ file = "README.md", pattern = 'require%("@lpm/luau%-api@v([%d%.]+)"%)' },
		},
	},
}
