#!/usr/bin/env sh
set -eu

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Include both test targets so SourceKit can resolve their compiler settings.
xcodebuild -quiet -project CarDashboard.xcodeproj -scheme CarDashboard \
  -destination "${1:-generic/platform=iOS Simulator}" build-for-testing
