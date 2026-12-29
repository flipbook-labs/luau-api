# Changelog

All notable changes to this project will be documented in this file.

## v0.1.0

Features 2 · Internal 1

### Features

- Add the LuauApi library, compiled CLI (`extract` and `diff`), and GitHub Action for public API extraction and diffing. ([#1](https://github.com/flipbook-labs/luau-api/pull/1))

- Include `categoryOrder` on `ApiSurface` and pre-formatted multi-line `declaration` strings on extracted exports. ([#4](https://github.com/flipbook-labs/luau-api/pull/4))

### Internal

- Temporarily omit macOS arm64 builds from the release matrix while GitHub hosted macOS runners are unavailable. ([#6](https://github.com/flipbook-labs/luau-api/pull/6))
