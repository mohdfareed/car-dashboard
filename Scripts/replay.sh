#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ! -f $1 ]]; then
    echo 'Usage: ./Scripts/replay.sh <recording.jsonl>' >&2
    exit 2
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Use the app's decoder sources, with no Bluetooth transport or app container.
xcrun --sdk macosx swiftc -parse-as-library -o "$work/replay" \
    Scripts/_Replay.swift CarDashboard/Sources/Recording/ConnectionTrace.swift \
    CarDashboard/Sources/OBD/{OBD,OBDReader,Parameter,AdditionalParameter,VehicleInformation,VehicleRequests,CamryReader,CamrySignals}.swift \
    CarDashboard/Core/{Diagnostics,Metric,TireSample,VehicleIdentity,VehicleProfile,VehicleAlerts}.swift \
    CarDashboardShared/{DisplayUnits,VehicleSnapshot}.swift
"$work/replay" "$1"
