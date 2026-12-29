local run = require("./lib/run")

run({
	"luau-lsp",
	"analyze",
	"--settings=./.vscode/settings.json",
	"init.luau",
	"cli.luau",
	"src",
	".lute",
})
