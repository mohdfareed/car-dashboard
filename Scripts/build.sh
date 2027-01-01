#!/bin/bash
set -euo pipefail
CDPATH='' cd -- "$(dirname "$0")/.."
usage="Usage: $0 [--test [destination] | --check | --fix | --device | destination]"
case ${1:-} in
    --help) echo "$usage"; exit 0 ;;
    --check|--fix)
        (( $# == 1 )) || { echo "$usage" >&2; exit 2; }
        source Scripts/lib/check.sh
        ;;
esac

source Scripts/lib/xcode-env.sh
case ${1:-} in
    --test)
        shift
        (( $# <= 1 )) && [[ ${1:-} != -* ]] || fail "$usage"
        source Scripts/lib/test.sh
        ;;
    --device)
        (( $# == 1 )) || fail "$usage"
        shift
        source Scripts/lib/device.sh
        ;;
    -*) fail "$usage" ;;
    *)
        (( $# <= 1 )) || fail "$usage"
        target=${1:-$(destination)}
        xcodebuild -quiet "${xcode[@]}" -configuration Debug -destination "$target" build-for-testing
        ;;
esac
