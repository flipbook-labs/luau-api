# LuauApi

LuauApi extracts a Luau package's public API surface, doc comments, and source locations to JSON, and diffs two API snapshots to surface breaking and compatible changes. It reads your existing project configuration, type definitions, and installed packages without invoking package managers or build tools.

It runs as a GitHub Action on pull requests, as a compiled CLI for local runs and docs generation, and as a Luau library from `pkg.luau`.

## Install

As a GitHub Action:

```yaml
- uses: flipbook-labs/luau-api@v0.1.0
```

With Rokit, for the CLI:

```sh
rokit add flipbook-labs/luau-api
```

With Lute, for the Luau library, add this to `pkg.luau` and run `lute pkg install --vendor`:

```luau
["luau-api"] = {
	rev = "v0.1.0",
	sourceKind = "github",
	source = "https://github.com/flipbook-labs/luau-api",
},
```

## Use

Attach an `api.json` snapshot to each GitHub release so pull requests have a baseline to compare against. With Changewrite, add it to `post-draft-hook`:

```yaml
post-draft-hook: |
  luau-api extract --entry src/init.luau --ref "$CHANGEWRITE_TAG" --out api.json
  "$CHANGEWRITE_BIN" attach --tag "$CHANGEWRITE_TAG" --files api.json
```

Then add the GitHub Action to a pull request workflow after installing your toolchain and dependencies:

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

    - uses: CompeyDev/setup-rokit@v0.2.2
      with:
        version: v1.2.0

    - name: Install Dependencies
      run: lute run install

    - uses: flipbook-labs/luau-api@v0.1.0
      with:
        gate: "true"
```

Run the CLI locally to extract API JSON for docs or compare two snapshots:

```sh
luau-api extract --entry src/init.luau --out docs/src/data/api.json
luau-api diff baseline-api.json docs/src/data/api.json --gate
```

Import the library in Luau when you want programmatic access to the extracted API or diff report:

```luau
local LuauApi = require("@lpm/luau-api@v0.1.0")

local surface = LuauApi.extractApiSurface(".", "src/init.luau", "main")
local json = LuauApi.serializeJson(surface, true)
```

## Commands

- `extract`: Extracts every exported value, `export type`, doc comment, category, and source location from `--entry` and writes JSON to `--out` or standard output. Reads your `.config.luau` or `.luaurc` aliases, an existing `sourcemap.json` or `--sourcemap`, and optional `--defs`, `--settings`, and `--platform` flags passed to `luau-lsp`.
- `diff <base> <current>`: Compares two extracted API JSON snapshots, prints a Markdown report, and optionally writes `--markdown-out` and `--json-out`. Pass `--gate` to fail when breaking or unresolved value export changes lack a Changewrite entry with `bump = "major"` or `flags = { "Breaking" }`, and add `--gate-types` to fail on breaking or unresolved type exports too.

Run `luau-api help` or `luau-api <command> --help` for every flag and option.

## Action inputs

| Name | Required | Description | Default |
| --- | --- | --- | --- |
| `base` | No | Path to the baseline API JSON file. Downloads `asset-name` from the latest GitHub release when omitted. | `""` |
| `current` | No | Path to the current API JSON file. Extracts from `entry` when omitted. | `""` |
| `asset-name` | No | Release asset filename to download when `base` is omitted. | `api.json` |
| `entry` | No | Entry module path relative to the repository root, used when `current` is omitted. | `src/init.luau` |
| `sourcemap` | No | Path to an existing Rojo sourcemap JSON file, used when `current` is omitted. | `""` |
| `defs` | No | Path to a Luau global type definitions file, used when `current` is omitted. | `""` |
| `settings` | No | Path to a `luau-lsp` settings JSON file, used when `current` is omitted. | `""` |
| `platform` | No | Luau platform passed to `luau-lsp`, either `standard` or `roblox`, used when `current` is omitted. | `""` |
| `gate` | No | Fail when breaking or unresolved value export changes lack a major or Breaking Changewrite entry. | `"false"` |
| `gate-types` | No | Also fail the gate on breaking or unresolved type export changes. | `"false"` |
| `changes-dir` | No | Directory containing pending Changewrite entries for the gate check. | `.changes` |
| `comment` | No | Post or update the Markdown report as a pull request comment. | `"true"` |
| `write-summary` | No | Write the Markdown report to the GitHub job summary. | `"true"` |
| `json-out` | No | Path to write the JSON diff report. | `""` |
| `github-token` | No | Token used to download release assets and post pull request comments. | `${{ github.token }}` |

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
