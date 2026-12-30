# Changelog

All notable changes to this project will be documented in this file.

## v0.2.0

Changes 1

### Changes

- Summarize API diffs by top-level export with baseline links and gate all breaking public API changes by default. ([#12](https://github.com/flipbook-labs/luau-api/pull/12))

  <details>
  <summary>Details</summary>

  Exported type changes appear once on their own type, structurally identical alias renames are treated as unchanged, commit SHAs shorten to 7 characters and link to their commit, unchecked exports appear in one section, and breaking changes to both value and type exports are unified under `hasBreakingChanges` and gated by default in the GitHub Action.

  </details>

## v0.1.1

Features 1 · Fixes 1

### Features

- Re-enable macOS arm64 release binaries in the build matrix. ([#8](https://github.com/flipbook-labs/luau-api/pull/8))

### Fixes

- Use `@self` and relative requires in root entrypoints so vendored `@lpm/luau-api` packages resolve without a root `.config.luau`. ([#9](https://github.com/flipbook-labs/luau-api/pull/9))

## v0.1.0

Features 2 · Internal 1

### Features

- Add the LuauApi library, compiled CLI (`extract` and `diff`), and GitHub Action for public API extraction and diffing. ([#1](https://github.com/flipbook-labs/luau-api/pull/1))

- Include `categoryOrder` on `ApiSurface` and pre-formatted multi-line `declaration` strings on extracted exports. ([#4](https://github.com/flipbook-labs/luau-api/pull/4))

### Internal

- Temporarily omit macOS arm64 builds from the release matrix while GitHub hosted macOS runners are unavailable. ([#6](https://github.com/flipbook-labs/luau-api/pull/6))
