#!/bin/bash
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

mkdir -p build
results=$(mktemp -d build/tests.XXXXXX)
echo "Test artifacts: $results"

xcodebuild -project CarDashboard.xcodeproj -scheme CarDashboard \
  -destination "${1:-${TEST_DESTINATION:-platform=iOS Simulator,name=iPhone Duo}}" \
  -parallel-testing-enabled NO -resultBundlePath "$results/Tests.xcresult" \
  test 2>&1 | tee "$results/xcodebuild.log"
