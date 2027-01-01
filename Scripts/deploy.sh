#!/bin/bash
set -euo pipefail
CDPATH='' cd -- "$(dirname "$0")/.."

usage="Usage: $0 [--testflight]"
if (( $# == 0 )); then
    source Scripts/lib/xcode-env.sh
    mkdir -p build
    archive="$(mktemp -d "$PWD/build/archive.XXXXXX")/App.xcarchive"
    archive_app "$archive"
    echo "Open $archive in Xcode to distribute it."
    exit 0
fi

case "$1:$#" in
    --help:1) echo "$usage"; exit 0 ;;
    --testflight:1) ;;
    *) echo "$usage" >&2; exit 2 ;;
esac

repo=$(gh api 'repos/{owner}/{repo}' --jq .full_name)
sha=$(git rev-parse HEAD)
changes=$(git status --porcelain)
main=$(gh api "repos/$repo/branches/main" --jq .commit.sha)
if [[ -n $changes || $sha != "$main" ]]; then
    echo "Deploy from a clean checkout of the latest main commit." >&2
    exit 1
fi

# The shared workflow rechecks this commit before signing.
ci=$(gh api "repos/$repo/actions/workflows/ci.yml/runs?event=push&branch=main&head_sha=$sha&per_page=1" \
    --jq '.workflow_runs[0] | select(. != null) | [.id, (.conclusion // .status), .html_url] | @tsv')
if [[ -z $ci ]]; then
    echo "No push CI found for $sha. https://github.com/$repo/actions/workflows/ci.yml" >&2
    exit 1
fi
IFS=$'\t' read -r run status link <<< "$ci"
if [[ $status != success ]]; then
    echo "CI for ${sha:0:8} is $status. $link" >&2
    exit 1
fi
if ! gh api "repos/$repo/actions/runs/$run/jobs?per_page=100" --paginate --slurp |
    jq -e --arg sha "$sha" '[.[].jobs[]] | length > 0 and all(.head_sha == $sha and .conclusion == "success")' >/dev/null; then
    echo "Could not confirm every CI job passed. $link" >&2
    exit 1
fi

gh api --method POST -H 'X-GitHub-Api-Version: 2026-03-10' \
    "repos/$repo/actions/workflows/cd.yml/dispatches" -f ref=main -f "inputs[commit]=$sha" --jq .html_url
