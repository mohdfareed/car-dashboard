#!/bin/bash
set -e
CDPATH='' cd -- "$(dirname "$0")/.."
if (( $# > 1 )) || [[ $# == 1 && $1 != --tools-only ]]; then
    echo "Usage: $0 [--tools-only]" >&2
    exit 2
fi

missing=()
command -v jq >/dev/null || missing+=(jq)
command -v typos >/dev/null || missing+=(typos-cli)
if [[ -d /Applications/Zed.app ]] || command -v zed >/dev/null; then
    command -v xcode-build-server >/dev/null || missing+=(xcode-build-server)
fi

if (( ${#missing[@]} )); then
    if ! command -v brew >/dev/null; then
        echo "Install Homebrew or these tools, then rerun setup: ${missing[*]}" >&2
        exit 1
    fi
    brew install "${missing[@]}"
fi

if [[ ${1:-} == --tools-only ]] || jq -e '.project == "" and .platforms == {}' app.json >/dev/null; then
    echo "Development tools ready."
    exit 0
fi

source Scripts/lib/xcode-env.sh
if command -v xcode-build-server >/dev/null; then
    xcode-build-server config "${xcode[@]}"
fi

# Give SourceKit the compiler settings for app and test targets.
exec Scripts/build.sh
