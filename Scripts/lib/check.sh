# shellcheck shell=bash
if ! command -v typos >/dev/null; then
    echo "Install typos with: brew install typos-cli" >&2
    exit 1
fi
if [[ -z ${DEVELOPER_DIR:-} && $(xcode-select -p) == */CommandLineTools ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# Check tracked and new source files, skipping ignored builds and dependencies.
swift_files() {
    git ls-files -z --cached --others --exclude-standard -- '*.swift' |
        while IFS= read -r -d '' file; do
            if [[ -f $file && ! -L $file ]]; then printf './%s\0' "$file"; fi
        done
}

if [[ ${1:-} == --fix ]]; then
    typos --write-changes --no-check-filenames
    swift_files | xargs -0 -r xcrun swift-format format --in-place
fi
status=0
swift_files | xargs -0 -r xcrun swift-format lint --strict || status=1
typos || status=1
exit "$status"
