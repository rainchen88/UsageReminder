#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
frameworks="$PWD/.build/sparkle-2.11.0/Sparkle.xcframework/macos-arm64_x86_64"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -F "$frameworks" -framework Sparkle -Xlinker -rpath -Xlinker "$frameworks" \
    "${sources[@]}" Tests/RhythmIntegration.swift -o "$test_dir/rhythm-ui"
"$test_dir/rhythm-ui"
