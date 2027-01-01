#!/bin/bash
set -e
usage="Usage: $0 [--headless | --debug | --screenshot | --record] [simulator name or UDID] | --device | --check-device"
if [[ ${1:-} == --help ]]; then echo "$usage"; exit 0; fi
# shellcheck source=Scripts/lib/xcode-env.sh
source "$(dirname "$0")/lib/xcode-env.sh"

headless=false
case ${1:-} in
    --device|--check-device)
        (( $# == 1 )) || fail "$usage"
        source Scripts/lib/device.sh
        exit 0
        ;;
    --screenshot|--record)
        (( $# <= 2 )) && [[ ${2:-} != -* ]] || fail "$usage"
        [[ $platform != macOS ]] || fail "Use Shift-Command-5 to capture the Mac app window."
        action=screenshot
        extension=png
        if [[ ${1:-} == --record ]]; then
            action=recordVideo
            extension=mov
        fi
        shift

        device=$(simulator "${1:-}")
        xcrun simctl list devices booted -j | jq -e --arg id "$device" 'any(.devices[][]; .udid == $id)' >/dev/null ||
            fail "Run Scripts/run.sh for this simulator first."
        mkdir -p build
        output="$(mktemp -d "$PWD/build/demo.XXXXXX")/$platform.$extension"
        echo "Saving $output"
        if [[ $action == recordVideo ]]; then echo "Press Control-C to finish."; fi
        exec xcrun simctl io "$device" "$action" --display="${SIMULATOR_DISPLAY:-primary}" "$output"
        ;;
    --headless) headless=true; debug=; shift ;;
    --debug) debug=--wait-for-debugger; shift; mkdir -p build ;;
    -*) fail "$usage" ;;
    *) debug= ;;
esac
(( $# <= 1 )) && [[ ${1:-} != -* ]] || fail "$usage"

if [[ $headless == true && $platform == macOS ]]; then
    fail "For macOS, use UI test attachments for a background demo."
fi

target=$(destination "${1:-}")
xcodebuild -quiet "${xcode[@]}" -configuration Debug -destination "$target" build
app=$(app_path "$target")
if [[ $platform == macOS ]]; then
    if [[ -n $debug ]]; then
        executable=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
        printf 'target create "%s"\nprocess launch --stop-at-entry\n' \
            "$app/Contents/MacOS/$executable" > build/attach.lldb
    else
        open "$app"
    fi
    exit 0
fi

device=${target##*id=}
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl bootstatus "$device" -b
if [[ $headless == false ]]; then
    if [[ -d $(xcode-select -p)/Applications/Simulator.app || -d ${DEVELOPER_DIR:-}/Applications/Simulator.app ]]; then
        open -a Simulator --args -CurrentDeviceUDID "$device"
    else
        open "devices://device/open?id=$device"
    fi
fi
xcrun simctl install "$device" "$app"
launch=$(xcrun simctl launch --terminate-running-process ${debug:+"$debug"} "$device" "$bundle")
echo "$launch"
if [[ -n $debug ]]; then
    pid=${launch##* }
    [[ $pid =~ ^[0-9]+$ ]] || fail "Missing simulator process ID."
    printf 'process attach --pid %s\n' "$pid" > build/attach.lldb
fi
