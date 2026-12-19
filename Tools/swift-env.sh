#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null || xcrun --sdk macosx --show-sdk-path)"
cache="${SWIFT_MODULE_CACHE_PATH:-${TMPDIR:-/private/tmp}/agent-island-swift-cache}"
minimum="$(plutil -extract LSMinimumSystemVersion raw Tools/Info.plist)"
common=(-sdk "$sdk" -module-cache-path "$cache")
flags=("${common[@]}" -target "$(uname -m)-apple-macos$minimum")
core=(Sources/{Registry,Antigravity,Events,Status,Scanner}.swift)
views=(Sources/{LuluMotion,LuluAvatar,NotchShape,NotchPanel,IslandModel,IslandView,Placement}.swift)
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/agent-island.XXXXXXXX")"
