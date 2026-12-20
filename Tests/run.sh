#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
swiftc -swift-version 5 Sources/Config.swift Sources/Wellness.swift Sources/Rhythm.swift Sources/SessionTiming.swift Tests/SessionTimingTests.swift \
  -o "$test_dir/session-tests"
"$test_dir/session-tests"
