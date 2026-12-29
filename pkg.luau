return {
	package = {
		name = "LuauApi",
		version = "0.1.0",
		files = {
			"/init.luau",
			"/cli.luau",
			"/src/**",
			"/src/.config.luau",
			"!**/*.spec.luau",
			"/README.md",
			"/LICENSE",
		},
		dependencies = {
			archivist = {
				rev = "v0.3.1",
				sourceKind = "github",
				source = "https://github.com/flipbook-labs/archivist",
			},
			batteries = {
				rev = "v1.0.1-nightly.20261219",
				sourceKind = "github",
				source = "https://github.com/luau-lang/lute",
				target = "batteries",
			},
		},
		dev_dependencies = {
			["agent-skills"] = {
				rev = "v0.10.1",
				sourceKind = "github",
				source = "https://github.com/flipbook-labs/agent-skills",
			},
			["code-quality"] = {
				rev = "v0.11.0",
				sourceKind = "github",
				source = "https://github.com/flipbook-labs/code-quality",
				target = "workspace/code-quality",
			},
		},
	},
}
