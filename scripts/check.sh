#!/usr/bin/env bash
# Verifies the project builds and the core passes its tests.
#
# Run this on a Mac before opening Xcode. It needs no Xcode project and no
# Gateway, so it isolates the protocol core from the UI layer.
#
#   ./scripts/check.sh
#
# Exit code 0 means the core is sound.

set -euo pipefail

cd "$(dirname "$0")/.."

echo "==> swift version"
if command -v swift >/dev/null 2>&1; then
  swift --version
else
  echo "swift not found. Install Xcode and run:"
  echo "  export TOOLCHAINS=\$(sudo xcode-select -p)"
  exit 1
fi

echo
echo "==> building"
swift build

echo
echo "==> running tests"
swift test

echo
echo "==> generating the Xcode project"
if command -v xcodegen >/dev/null 2>&1; then
  ./scripts/generate-xcodeproj.sh
else
  echo "XcodeGen not installed; skipping project generation."
  echo "Install it with: brew install xcodegen"
fi

echo
echo "All checks passed."
echo "Next: open App/OpenClawLAN.xcodeproj and run on a device."
echo "See BUILDING.md for the full walkthrough."
