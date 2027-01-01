#!/usr/bin/env bash
# Generates App/OpenClawLAN.xcodeproj from App/project.yml using XcodeGen.
#
# The project format is the old NeXTSTEP plist. Hand-writing one is error
# prone and cannot be validated without Xcode, so XcodeGen writes it instead.
#
# Install XcodeGen with:
#   brew install xcodegen
#   # or on Linux: cargo install xcodegen
#
# Usage:
#   scripts/generate-xcodeproj.sh

set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
  cat >&2 <<'EOF'
XcodeGen is not installed.

  macOS:  brew install xcodegen
  Linux:  cargo install xcodegen

Or let CI generate it: the iOS Build workflow installs XcodeGen and generates
the project before building.
