#!/usr/bin/env bash
# An edited event can still carry the previous base's synthetic merge ref.
# Start from actions/checkout's shallow clone and build the event's exact pair.
set -euo pipefail
: "${BASE_SHA:?missing PR base}" "${HEAD_SHA:?missing PR head}"
[[ "$BASE_SHA" =~ ^[0-9a-f]{40}$ && "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]]
git fetch --no-tags --unshallow origin "$BASE_SHA" "$HEAD_SHA"
tree=$(git merge-tree --write-tree "$BASE_SHA" "$HEAD_SHA")
commit=$(git -c user.name=CI -c user.email=ci@localhost commit-tree "$tree" \
  -p "$BASE_SHA" -p "$HEAD_SHA" -m "Test retargeted PR merge")
git checkout --detach "$commit"
echo "Retargeted PR: base $BASE_SHA, head $HEAD_SHA, tree $tree"
