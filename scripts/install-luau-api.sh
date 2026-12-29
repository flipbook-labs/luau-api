#!/usr/bin/env bash

# Put the luau-api binary on disk and export LUAU_API_BIN for later steps.
# Locates changewrite.luau relative to itself, not via $GITHUB_ACTION_PATH, so
# it works from any action's subdirectory.
set -euo pipefail

# A caller can pre-set LUAU_API_BIN to run their own binary rather than a
# release download. Consumers leave it unset and get the release below.
if [[ -n "${LUAU_API_BIN:-}" ]]; then
	echo "Using preset luau-api binary: $LUAU_API_BIN"
	exit 0
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version="$(sed -n 's/^[[:space:]]*current = "\([^"]*\)".*/\1/p' "$script_dir/../changewrite.luau" | head -n 1)"
if [[ -z "$version" ]]; then
	echo "Failed to parse version from changewrite.luau"
	exit 1
fi

case "${RUNNER_OS}/${RUNNER_ARCH}" in
	Linux/X64)
		zip="luau-api-linux-x86_64.zip"
		bin="luau-api"
		;;
	macOS/ARM64)
		zip="luau-api-macos-arm64.zip"
		bin="luau-api"
		;;
	Windows/X64)
		zip="luau-api-windows-x86_64.zip"
		bin="luau-api.exe"
		;;
	*)
		echo "Unsupported platform: ${RUNNER_OS}/${RUNNER_ARCH}"
		exit 1
		;;
esac

tmp="$(mktemp -d)"
if ! gh release download "v${version}" \
	--repo flipbook-labs/luau-api \
	--pattern "$zip" \
	--dir "$tmp"; then
	echo "::warning::Could not download the binary for v${version}. Falling back to the latest release. This is expected on the publish PR, which bumps the version before its release exists. Otherwise, check that the version in changewrite.luau has a published release."
	gh release download \
		--repo flipbook-labs/luau-api \
		--pattern "$zip" \
		--dir "$tmp"
fi

unzip -q "$tmp/$zip" "$bin" -d "$tmp"
[[ "$RUNNER_OS" != "Windows" ]] && chmod +x "$tmp/$bin"

echo "LUAU_API_BIN=$tmp/$bin" >> "$GITHUB_ENV"
