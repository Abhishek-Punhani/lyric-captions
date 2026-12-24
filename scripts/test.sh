#!/bin/bash
# Runs every test. With only the Command Line Tools installed, SwiftPM does not always find the
# Swift Testing macro plug-in by itself, so its folder is passed explicitly when it exists.
set -euo pipefail
cd "$(dirname "$0")/.."
plugins="$(dirname "$(xcrun -f swiftc)")/../lib/swift/host/plugins/testing"
extra=()
[ -d "$plugins" ] && extra=(-Xswiftc -plugin-path -Xswiftc "$plugins")
exec swift test ${extra[@]+"${extra[@]}"} "$@"
