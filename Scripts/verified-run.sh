#!/bin/bash
# Print the run that actually tested this commit. A miss means test in CI or stop in CD.
set -euo pipefail

api="repos/$GITHUB_REPOSITORY/actions"
runs=$(gh api "$api/workflows/verify.yml/runs?head_sha=$GITHUB_SHA&per_page=100" |
  jq -ce --arg repo "$GITHUB_REPOSITORY" --arg sha "$GITHUB_SHA" --arg current "$GITHUB_RUN_ID" '
    select(.total_count <= 100) |
    [.workflow_runs[] | select((.id | tostring) != $current and .head_sha == $sha
      and .head_repository.full_name == $repo and .path == ".github/workflows/verify.yml"
      and (.head_branch == "main" or .head_branch == "verify/direct")
      and (.event == "push" or .event == "workflow_dispatch"))]
    | sort_by(.created_at, .id) | reverse')

# A manual run can invalidate a result, but cannot authorize a deployment.
if [[ ${1:-} == --deploy ]]; then
  main=$(jq -er 'first(.[] | select(.event == "push" and .head_branch == "main"))
    | select(.conclusion == "success") | .id' <<< "$runs")
  jobs=$(gh api "$api/runs/$main/jobs")
  if jq -e 'any(.jobs[]; .name == "iOS verification" and .conclusion == "skipped")
    and any(.jobs[]; .name == "Check previous verification" and .conclusion == "success")' \
    <<< "$jobs" >/dev/null; then
    # Revalidate the original job independently of the lightweight main run.
    runs=$(jq -c --argjson main "$main" 'map(select(.id != $main))' <<< "$runs")
  fi
fi

run=$(jq -er '
  first(.[] | select(.event == "push")) as $source |
  select($source.conclusion == "success" and
    all(.[]; .conclusion == "success" or
      (.status == "completed" and .updated_at < $source.run_started_at))) |
  $source.id' <<< "$runs")
gh api "$api/runs/$run/jobs" | jq -e --arg sha "$GITHUB_SHA" '
  any(.jobs[]; .head_sha == $sha and .name == "iOS verification" and .conclusion == "success"
    and any(.steps[]; .name == "Build and test" and .conclusion == "success"))' >/dev/null
echo "$run"
