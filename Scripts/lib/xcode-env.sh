# shellcheck shell=bash
# Sourced by the local Xcode commands in Scripts/.
set -euo pipefail
CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../.."

fail() { echo "$*" >&2; exit 1; }

if [[ -z ${DEVELOPER_DIR:-} && $(xcode-select -p) == */CommandLineTools ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

require_json_project() {
    [[ -f $1/project.xcproj && ! -e $1/project.pbxproj ]] ||
        fail "Use the JSON project format ($1/project.xcproj). Convert legacy projects in Xcode."
}

project=$(jq -er '.project | select(length > 0)' app.json) || fail "Set project in app.json."
[[ -d "$project" ]] || fail "Cannot find $project."
case "$project" in
    *.xcworkspace) kind=-workspace ;;
    *.xcodeproj) kind=-project; require_json_project "$project" ;;
    *) fail "Set project to the .xcodeproj directory or its .xcworkspace in app.json." ;;
esac

platform=${APP_PLATFORM:-$(jq -r '.platforms | keys_unsorted[0] // empty' app.json)}
scheme=$(jq -er --arg os "$platform" '.platforms[$os].scheme | select(length > 0)' app.json) || {
    choices=$(jq -r '.platforms | keys_unsorted | join(", ")' app.json)
    fail "No shared scheme for '$platform' in app.json. Configured platforms: ${choices:-none}"
}
xcode=("$kind" "$project" -scheme "$scheme")

# A workspace can include multiple projects. Validate the app targets in this scheme.
if [[ $kind == -workspace ]]; then
    projects=$(xcodebuild "${xcode[@]}" -destination "generic/platform=$platform" -showBuildSettings -json |
        jq -er '[.[].buildSettings | select(.WRAPPER_EXTENSION == "app" or .WRAPPER_EXTENSION == "appex")
            | .PROJECT_FILE_PATH] | unique[]') || fail "Cannot resolve the app projects for $scheme."
    while IFS= read -r path; do require_json_project "$path"; done <<< "$projects"
fi

archive_app() {
    local path=$1 configuration
    shift
    configuration=$(jq -r --arg os "$platform" '.platforms[$os].configuration // "Release"' app.json)
    xcodebuild -quiet "${xcode[@]}" -configuration "$configuration" \
        -destination "generic/platform=$platform" -archivePath "$path" "$@" archive
}

# Intersect available devices with Xcode's eligible destinations for this scheme.
simulator() {
    local destinations
    destinations=$(xcodebuild "${xcode[@]}" -showdestinations)
    xcrun simctl list devices available -j | jq -er --arg os "$platform" \
        --arg list "${destinations%%Ineligible*}" --arg name "${1:-}" '
        [.devices[][] | .udid as $id
            | select($list | split("\n") | any(contains("platform:" + $os + " Simulator,")
                and contains("id:" + $id)))
            | select($name == "" or .name == $name or $id == $name)]
        | sort_by(.state != "Booted", (.name | startswith("iPhone") | not))
        | .[0].udid // error("No compatible " + $os + " simulator found for " + $name)'
}

destination() {
    if [[ $platform == macOS ]]; then
        echo 'platform=macOS'
    else
        local id
        id=$(simulator "${1:-}") || return 1
        echo "platform=$platform Simulator,id=$id"
    fi
}

# Resolve the built product from Xcode, including custom DerivedData paths.
app_path() {
    xcodebuild "${xcode[@]}" -configuration Debug -destination "$1" -showBuildSettings -json |
        jq -er '[.[].buildSettings | select(.WRAPPER_EXTENSION == "app")
            | .TARGET_BUILD_DIR + "/" + .FULL_PRODUCT_NAME] | unique |
            if length == 1 then .[0] else error("Choose a scheme with one app product") end'
}
