#!/bin/zsh
# Runs the macOS tests of the Modules package without Xcode. Arguments go to `swift test`, e.g.
#   Scripts/test-macos-modules.sh --filter OpenAIAddressTests
set -euo pipefail
repo=${0:A:h:h}
# Leaves out the iOS-only targets (see the end of Modules/Package.swift).
export ONLYSWITCH_MACOS_ONLY=1
exec swift test --package-path "$repo/Modules" "$@"
