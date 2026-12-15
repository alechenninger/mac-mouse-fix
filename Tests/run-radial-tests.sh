#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
output=$(mktemp -d "${TMPDIR:-/tmp}/radial-tests.XXXXXXXX")
trap 'rm -rf "$output"' EXIT
xcrun swiftc -module-cache-path "${SWIFT_MODULECACHE_PATH:-$output/modules}" \
    -import-objc-header Shared/Constants.h Shared/RadialMenu/*.swift \
    Helper/Core/Buttons/{RadialPress,RadialMenuOverlay}.swift Tests/RadialMenuTests.swift -o "$output/radial-tests"
"$output/radial-tests"
