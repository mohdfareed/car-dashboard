# shellcheck shell=bash

# Provided by xcode-env.sh in the calling script.
declare -a xcode

target=${1:-${TEST_DESTINATION:-$(destination "iPhone Duo")}}
mkdir -p build
results=$(mktemp -d "$PWD/build/tests.XXXXXX")
echo "Test artifacts: $results"

status=0
xcodebuild "${xcode[@]}" -destination "$target" -parallel-testing-enabled NO \
    -resultBundlePath "$results/Tests.xcresult" \
    test 2>&1 | tee "$results/xcodebuild.log" || status=$?
if (( status != 0 )); then
    echo "Tests failed. See $results/xcodebuild.log" >&2
    [[ -d $results/Tests.xcresult ]] || exit "$status"
    xcrun xcresulttool get test-results summary --path "$results/Tests.xcresult" |
        jq -r '.testFailures[]? | "\(.testIdentifierString): \(.failureText)"' >&2 || true
fi

# Keep screenshots from UI tests next to the log, including on failed runs.
screens="$results/screenshots"
exports=$(mktemp -d)
trap 'rm -rf "$exports"' EXIT
if xcrun xcresulttool export attachments --path "$results/Tests.xcresult" \
    --output-path "$exports" --filter '*.png' >/dev/null && [[ -f $exports/manifest.json ]]; then
    mkdir -p "$screens"
    jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' \
        "$exports/manifest.json" | while IFS=$'\t' read -r file label; do
        [[ $file =~ ^[[:alnum:]-]+\.png$ ]] || continue
        name=${label%%_[0-9]*}
        if [[ $name =~ ^[[:alnum:]-]+$ && ! -e $screens/$name.png ]]; then
            mv "$exports/$file" "$screens/$name.png"
        else
            mv "$exports/$file" "$screens/"
        fi
    done
fi
exit "$status"
