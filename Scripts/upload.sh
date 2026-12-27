#!/bin/bash
set -euo pipefail

: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_PRIVATE_KEY:?}"
umask 077
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
key="$temp/AuthKey.p8"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY

team=$(awk '$1 == "DEVELOPMENT_TEAM" {print $3}' CarDashboard/App.xcconfig)
options="$temp/ExportOptions.plist"

plutil -create xml1 "$options"
plutil -insert method -string app-store-connect "$options"
plutil -insert destination -string upload "$options"
plutil -insert teamID -string "${team:?}" "$options"
plutil -insert signingStyle -string automatic "$options"
plutil -insert manageAppVersionAndBuildNumber -bool YES "$options"
plutil -insert testFlightInternalTestingOnly -bool YES "$options"

xcodebuild -exportArchive -archivePath build/CarDashboard.xcarchive \
  -exportPath "$temp/export" -exportOptionsPlist "$options" \
  -allowProvisioningUpdates -authenticationKeyPath "$key" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
