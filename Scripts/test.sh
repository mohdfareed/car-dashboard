#!/bin/bash
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

mkdir -p build
results=$(mktemp -d build/tests.XXXXXX)
echo "Test artifacts: $results"

status=0
xcodebuild -project CarDashboard.xcodeproj -scheme CarDashboard \
  -destination "${1:-${TEST_DESTINATION:-platform=iOS Simulator,name=iPhone Duo}}" \
  -parallel-testing-enabled NO -resultBundlePath "$results/Tests.xcresult" \
  test 2>&1 | tee "$results/xcodebuild.log" || status=$?

# Expose the same UI test captures as ordinary PNG files in the CI artifact.
screens="$results/screenshots"
mkdir -p "$screens"
exports=$(mktemp -d)
trap 'rm -rf "$exports"' EXIT
xcrun xcresulttool export attachments --path "$results/Tests.xcresult" \
  --output-path "$exports" --filter '*.png'
jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' \
  "$exports/manifest.json" | while IFS=$'\t' read -r file label; do
    name=${label%%_[0-9]*}
    if [[ "$name" =~ ^[[:alnum:]-]+$ && ! -e "$screens/$name.png" ]]; then
      mv "$exports/$file" "$screens/$name.png"
    fi
  done
exit "$status"
