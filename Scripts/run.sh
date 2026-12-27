#!/usr/bin/env sh
set -eu

# Set the DEVELOPER_DIR to the default Xcode location if not already set.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Pause at launch until the debugger attaches.
if [ "${1:-}" = "--debug" ]; then
  wait_flag=--wait-for-debugger
  shift
else
  wait_flag=
fi

# Prefer a booted iPhone. An explicit name or UDID takes precedence.
device=$(xcrun simctl list devices available -j | jq -er --arg name "${1:-}" '
  [.devices[][] | select(.deviceTypeIdentifier | contains(".iPhone-"))
    | select($name == "" or .name == $name or .udid == $name)]
  | (map(select(.state == "Booted"))[0] // .[0]).udid
    // error("No available iPhone simulator matches " + $name)')

# Build the app for the selected simulator.
destination="platform=iOS Simulator,id=$device"
Scripts/build.sh "$destination"

# Respect the developer's DerivedData location and the target's bundle ID.
app=$(xcodebuild -scheme CarDashboard -destination "$destination" -showBuildSettings -json |
  jq -er '.[] | select(.target == "CarDashboard") | .buildSettings | .TARGET_BUILD_DIR + "/" + .FULL_PRODUCT_NAME')
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")

# Boot the simulator, install the app, and launch it.
xcrun simctl bootstatus "$device" -b
open "devices://device/open?id=$device"
xcrun simctl install "$device" "$app"
launch=$(xcrun simctl launch --terminate-running-process $wait_flag "$device" "$bundle")
echo "$launch"

# SwiftUI previews can have the same process name. Attach only to this launch.
if [ -n "$wait_flag" ]; then
  pid=${launch##* }
  case "$pid" in ''|*[!0-9]*) echo "Missing simulator process ID" >&2; exit 1 ;; esac
  mkdir -p CarDashboard.xcodeproj/xcuserdata
  echo "process attach --pid $pid" > CarDashboard.xcodeproj/xcuserdata/attach.lldb
fi
