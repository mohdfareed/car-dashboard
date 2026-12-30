#!/bin/bash
set -euo pipefail

if (( $# == 0 )); then
    echo 'Usage: ./Scripts/replay.sh <recording.jsonl> [...]' >&2
    exit 2
fi
for file in "$@"; do
    [[ -f "$file" ]] || { echo "Missing recording: $file" >&2; exit 2; }
done

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Use the app's decoder sources, with no Bluetooth transport or app container.
xcrun --sdk macosx swiftc -parse-as-library -o "$work/replay" \
    Scripts/_Replay.swift CarDashboard/Sources/Recording/ConnectionTrace.swift \
    CarDashboard/Sources/OBD/{OBD,OBDReader,Parameter,AdditionalParameter,VehicleInformation,VehicleRequests,CamryReader,CamrySignals}.swift \
    CarDashboard/Core/{Diagnostics,FeatureSection,Metric,TireSample,VehicleIdentity,VehicleProfile,VehicleAlerts}.swift \
    CarDashboardShared/{DisplayUnits,VehicleSnapshot}.swift
for file in "$@"; do
    if (( $# > 1 )); then printf '\n--- %s ---\n' "${file##*/}"; fi
    "$work/replay" "$file"
done
