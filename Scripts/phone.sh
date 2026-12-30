#!/bin/bash
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# The default is safe to run before heading out, even with a phone plugged in.
if (( $# > 1 )) || [[ $# == 1 && $1 != --run && $1 != --check ]]; then
    echo 'Usage: ./Scripts/phone.sh [--check | --run]' >&2
    exit 2
fi

if (( $# )); then
    phone=$(xcrun devicectl list devices --quiet --timeout 10 --omit-deprecated-fields-in-json --json-output - |
        jq -er '
            def stop($message): ($message + "\n") | halt_error(2);
            [.result.devices[] | select(.properties.hardware.productFamily == "iPhone"
                and .properties.connection.transportType == "wired"
                and .properties.connection.state != "unavailable")]
            | if length != 1 then stop("Connect exactly one unlocked iPhone with a USB data cable.")
              elif .[0].properties.connection.pairingState != "paired" then stop("Trust this Mac on the iPhone and pair in Xcode.")
              elif .[0].properties.state.developerModeStatus.disabled != null then stop("Enable Developer Mode in Settings → Privacy & Security, then restart and confirm.")
              else .[0].identifier end')
    echo "USB iPhone selected."
    if [[ $1 == --check ]]; then exit 0; fi
fi

echo "Building the iPhone Debug app…"
xcodebuild -quiet -project CarDashboard.xcodeproj -scheme CarDashboard \
    -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath build/phone build
app=build/phone/Build/Products/Debug-iphoneos/CarDashboard.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
if [[ ${1:-} != --run ]]; then
    echo "Built $bundle. Nothing installed."
    exit 0
fi

echo "Installing $bundle on the USB iPhone…"
xcrun devicectl device install app --device "$phone" --quiet "$app"
echo "Streaming filtered readings. Press Control-C to stop."
xcrun devicectl device process launch --device "$phone" --terminate-existing --console \
    --environment-variables '{"CAR_DASHBOARD_TRACE":"1"}' "$bundle" |
    jq --unbuffered -Rr '
        select(startswith("CX_TRACE ")) | ltrimstr("CX_TRACE ") | fromjson
        | [.ms, .kind, .name, .detail, .elapsedMS, .reply] | @tsv'
