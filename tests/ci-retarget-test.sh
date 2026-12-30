#!/usr/bin/env bash
# A base edit can arrive while the hosted merge ref still names the old base.
set -euo pipefail
helper="$(cd "$(dirname "$0")/.." && pwd)/.github/scripts/checkout-retarget.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=CI GIT_COMMITTER_NAME=CI
export GIT_AUTHOR_EMAIL=ci@localhost GIT_COMMITTER_EMAIL=ci@localhost
git init -q -b main "$tmp/origin"
cd "$tmp/origin"
echo initial >base
git add base
git commit -qm initial
old=$(git rev-parse HEAD)
git switch -qc topic
echo change >feature
git add feature
git commit -qm topic
head_sha=$(git rev-parse HEAD)
git switch -q main
echo updated >base
git commit -qam update
new=$(git rev-parse HEAD)
git switch -qc stale "$old"
git merge -q --no-ff -m stale "$head_sha"

for base_sha in "$old" "$new"; do
  expected=$(git merge-tree --write-tree "$base_sha" "$head_sha")
  git clone -q --depth=1 --branch stale "file://$tmp/origin" "$tmp/$base_sha"
  (
    cd "$tmp/$base_sha"
    BASE_SHA="$base_sha" HEAD_SHA="$head_sha" "$helper"
    [[ $(git rev-parse 'HEAD^{tree}') == "$expected" ]]
    [[ $(git rev-parse HEAD^1) == "$base_sha" && $(git rev-parse HEAD^2) == "$head_sha" ]]
  )
done
echo 'CI retarget tests: passed'
