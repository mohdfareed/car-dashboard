# shellcheck shell=bash
# Only an explicit run request may install a build and stream the filtered USB trace.
declare -a xcode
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
    if [[ $1 == --check-device ]]; then exit 0; fi
fi

target="generic/platform=iOS"
xcodebuild -quiet "${xcode[@]}" -configuration Debug -destination "$target" build
if (( ! $# )); then exit 0; fi

app=$(app_path "$target")
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
echo "Installing $bundle on the USB iPhone…"
xcrun devicectl device install app --device "$phone" --quiet "$app"
echo "Streaming filtered readings. Press Control-C to stop."
xcrun devicectl device process launch --device "$phone" --terminate-existing --console \
    --environment-variables '{"CAR_DASHBOARD_TRACE":"1"}' "$bundle" |
    jq --unbuffered -Rr '
        select(startswith("CX_TRACE ")) | ltrimstr("CX_TRACE ") | fromjson
        | [.ms, .kind, .name, .detail, .elapsedMS, .reply] | @tsv'
