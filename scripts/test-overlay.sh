#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sources=()
for file in AiTerminal/*.swift; do
    if [[ $file != AiTerminal/AiTerminalApp.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -target arm64-apple-macosx26.3 -default-isolation MainActor \
    -enable-upcoming-feature MemberImportVisibility -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -whole-module-optimization "${sources[@]}" Tests/OverlaySmoke.swift -o "$work/OverlaySmoke"
"$work/OverlaySmoke"
