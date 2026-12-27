#!/bin/bash
set -eu

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

if (( $# > 1 )) || [[ $# == 1 && $1 != --fix ]]; then
  echo "Usage: $0 [--fix]" >&2
  exit 2
fi

if ! command -v typos >/dev/null; then
  echo "Install typos with: brew install typos-cli" >&2
  exit 1
fi

targets=(CarDashboard CarDashboardShared CarDashboardWidget CarDashboardTests CarDashboardUITests)
if [[ ${1:-} == --fix ]]; then
  typos --write-changes --no-check-filenames
  xcrun swift-format format --in-place --recursive "${targets[@]}"
fi

status=0
xcrun swift-format lint --strict --recursive "${targets[@]}" || status=1
typos || status=1
exit "$status"
