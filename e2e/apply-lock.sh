#!/bin/bash
# Promote the patch produced by Actions, never infer a version from a local build.
set -euo pipefail

run=${1:?Run ID of the successful ios-ui-full workflow}
cd "$(git rev-parse --show-toplevel)"
sha=$(git rev-parse HEAD)
git diff --exit-code HEAD -- versions.lock

record=$(gh api "repos/{owner}/{repo}/actions/runs/$run" --jq '[.path, .head_sha, .conclusion, (.head_repository.id == .repository.id)] | join(" ")')
if [[ "$record" != ".github/workflows/ios-ui-full.yml $sha success true" ]]; then
    echo "Expected a successful ios-ui-full run on this repository at $sha" >&2
    exit 1
fi

fast=$(gh api "repos/{owner}/{repo}/actions/runs?head_sha=$sha&event=push" --jq '
    [.workflow_runs[] | select(.path == ".github/workflows/ci.yml")][0].conclusion')
if [[ "$fast" != success ]]; then
    echo "Missing successful push CI at $sha" >&2
    exit 1
fi

app=$(cd e2e && python3 -B -c 'from acceptance import APP; print(APP)')
ios=$(gh api "repos/{owner}/mk-app-ios/actions/runs?head_sha=$app" --jq '
    [.workflow_runs[] | select(.head_repository.id == .repository.id)] |
    [([.[] | select(.path == ".github/workflows/ci.yml" and .event == "push")][0].conclusion),
     ([.[] | select(.path == ".github/workflows/ios-ui-full.yml")][0].conclusion)] | join(" ")')
if [[ "$ios" != "success success" ]]; then
    echo "Missing successful iOS push CI or full UI at $app" >&2
    exit 1
fi

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
gh run download "$run" -n m3-versions -D "$dir"
if ! cmp -s versions.lock "$dir/versions.lock"; then
    git apply --index --include=versions.lock "$dir/versions.patch"
    cmp versions.lock "$dir/versions.lock"
fi
