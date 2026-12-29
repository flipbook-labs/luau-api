# LuauApi

LuauApi extracts a Luau package's public API surface, doc comments, and source locations, and diffs two versions to surface breaking and compatible changes. It works on Roblox packages built with Wally and Rojo as well as pure Lute packages.

You can run LuauApi as a GitHub Action on pull requests, invoke its Lute CLI locally, or import it as a Luau library from `pkg.luau`.

## Install

As a GitHub Action:

```yaml
- uses: flipbook-labs/luau-api@v0.1.0
```

With Lute, add this to `pkg.luau` and run `lute pkg install --vendor`:

```luau
["luau-api"] = {
	rev = "v0.1.0",
	sourceKind = "github",
	source = "https://github.com/flipbook-labs/luau-api",
},
```

## Use

Add the GitHub Action to a pull request workflow after checking out full git history and installing your toolchain and package dependencies:

```yaml
api-diff:
  runs-on: ubuntu-latest
  timeout-minutes: 5
  if: github.event_name == 'pull_request'
  permissions:
    contents: read
    pull-requests: write
  steps:
    - uses: actions/checkout@v7
      with:
        fetch-depth: 0

    - uses: CompeyDev/setup-rokit@b6ae4cc687c3e594f679977282191d4719daaf17 # v0.2.2
      with:
        version: v1.2.0

    - name: Install Dependencies
      run: lute run install

    - uses: flipbook-labs/luau-api@v0.1.0
      with:
        gate: "true"
```

Run the Lute CLI directly from your vendored `.lpm/` directory to extract API JSON for docs or diff against a release tag locally:

```sh
lute run .lpm/luau-api@v0.1.0/cli.luau extract --entry src/init.luau --out docs/src/data/api.json
lute run .lpm/luau-api@v0.1.0/cli.luau diff --base v1.0.0 --entry src/init.luau --gate
```

Import the library in Luau when you want programmatic access to the extracted IR or diff report:

```luau
local LuauApi = require("@lpm/luau-api@v0.1.0")

local surface = LuauApi.extractApiSurface(".", "src/init.luau", "main")
local json = LuauApi.serializeJson(surface, true)
```

## Commands

- `extract`: Extracts every exported value, `export type`, doc comment, category, and source location from `--entry` and writes JSON to `--out` or standard output.
- `diff`: Compares the working tree against `--base` or the latest git release tag, prints a Markdown report, and optionally writes `--markdown-out`, `--json-out`, and `--ir-out`. Pass `--gate` to fail when breaking or unresolved value export changes lack a Changewrite entry with `bump = "major"` or `flags = { "Breaking" }`.

Run `lute run cli.luau <command> --help` for every flag and option.

## Action inputs

| Name | Required | Description | Default |
| --- | --- | --- | --- |
| `entry` | No | Entry module path relative to the repository root. | `src/init.luau` |
| `base` | No | Git ref to compare against. Uses the latest release tag when omitted. | `""` |
| `project` | No | Rojo project file relative to the repository root. Auto-detected when omitted. | `""` |
| `gate` | No | Fail when breaking or unresolved value export changes lack a major or Breaking Changewrite entry. | `"false"` |
| `changes-dir` | No | Directory containing pending Changewrite entries for the gate check. | `.changes` |
| `comment` | No | Post or update the Markdown report as a pull request comment. | `"true"` |
| `write-summary` | No | Write the Markdown report to the GitHub job summary. | `"true"` |
| `json-out` | No | Path to write the JSON diff report. | `""` |
| `ir-out` | No | Path to write the working tree's extracted API JSON. | `""` |
| `github-token` | No | Token used to post pull request comments. | `${{ github.token }}` |

## Action outputs

- `has_breaking_changes`: `"true"` when the diff contains breaking changes to public value exports.
- `has_breaking_type_changes`: `"true"` when the diff contains breaking changes to public type exports.
- `recommended_bump`: `Major`, `Minor`, `Patch`, or `None`.
- `markdown_path`: Path to the generated Markdown report file.
- `json_path`: Path to the generated JSON diff report file.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT.
