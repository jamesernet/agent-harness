#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# TESTS_SHARD=k/n runs the k-th of n shards, so CI can split the suite across
# n jobs that together run each file once. Unset or empty runs every file. It
# is cleared here so a test that runs a copy of this script gets the whole of
# its own suite.
#
# Files are dealt to shards in snake order (1..n, then n..1, and so on): first
# the slow files slow-tests.txt names, slowest first, then the rest in glob
# order. That spreads the slowest files across the shards wherever they sort,
# so adding a file does not move them all into one shard (#756).
shard="${TESTS_SHARD:-1/1}"
unset TESTS_SHARD
if [[ ! "$shard" =~ ^[1-9][0-9]*/[1-9][0-9]*$ ]] || ((${shard%/*} > ${shard#*/})); then
  echo "TESTS_SHARD must be k/n with 1 <= k <= n, not '$shard'" >&2
  exit 2
fi
shard_index=$((${shard%/*} - 1))
shard_count="${shard#*/}"
ordered=()
listed=$'\n'
if [[ -f "$SCRIPT_DIR/slow-tests.txt" ]]; then
  while IFS= read -r name; do
    [[ "$name" == *-test.sh && -f "$SCRIPT_DIR/$name" ]] || continue
    [[ "$listed" != *$'\n'"$name"$'\n'* ]] || continue
    ordered+=("$SCRIPT_DIR/$name")
    listed="$listed$name"$'\n'
  done <"$SCRIPT_DIR/slow-tests.txt"
fi
for test_file in "$SCRIPT_DIR"/*-test.sh; do
  [[ "$listed" != *$'\n'"$(basename "$test_file")"$'\n'* ]] || continue
  ordered+=("$test_file")
done
test_files=()
index=0
for test_file in "${ordered[@]}"; do
  slot=$((index % shard_count))
  if (((index / shard_count) % 2 == 1)); then
    slot=$((shard_count - 1 - slot))
  fi
  if ((slot == shard_index)); then
    test_files+=("$test_file")
  fi
  index=$((index + 1))
done
if ((${#test_files[@]} == 0)); then
  echo "shard $shard: no test files"
  exit 0
fi
if [[ "$shard" != 1/1 ]]; then
  echo "shard $shard: ${#test_files[@]} of $index test files"
fi

# Git exports repository-local variables to hooks. Clear them before tests
# create temporary repositories, or their Git commands can mutate the caller.
while IFS= read -r variable; do
  unset "$variable"
done < <(git rev-parse --local-env-vars)

# Preserve only the dependency-cache path before tests isolate HOME and XDG.
# Skill sources stay free of node_modules, so installation never copies a
# browser runtime into managed accounts.
brand_runtime="$SCRIPT_DIR/../skills/site-visual-baseline/scripts/runtime.mjs"
if [[ -f "$brand_runtime" ]] && command -v node >/dev/null 2>&1; then
  export BRAND_TOKENS_RUNTIME="${BRAND_TOKENS_RUNTIME:-$(node "$brand_runtime" --path)}"
fi

# A configured workstation can install templates or resolve registered provider
# homes even when a test changes HOME. Keep the suite independent of caller Git
# and XDG configuration; individual tests still create their own fixtures.
unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_COUNT
# The outward-gate test can be pointed at another copy of the hook and told to
# carry on past a failure. Neither is the suite's business.
unset OUTWARD_GATE_HOOK OUTWARD_GATE_KEEP_GOING
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME
export GIT_CONFIG_NOSYSTEM=1
# Tests that run a skill's Python would otherwise leave __pycache__ under
# skills/, which outlives a rename of that skill and keeps its directory on disk.
export PYTHONDONTWRITEBYTECODE=1

# Test files run side by side, one per CPU; TESTS_JOBS=1 runs them one at a
# time. Each gets its own HOME, so no test can see another's leftovers, and its
# own TMPDIR, so a temporary directory a test never removes goes with the suite
# directory instead of piling up in the caller's (#842). Its output is held back
# and printed in the order above once every test has finished.
jobs="${TESTS_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
# macOS's TMPDIR ends in a slash. Left on, it puts a // in every test's TMPDIR,
# and a test that compares a mktemp path with one a hook printed then fails.
suite_parent="${TMPDIR:-/tmp}"
SUITE_TMP="$(mktemp -d "${suite_parent%/}/harness-suite.XXXXXX")"
export SUITE_TMP
trap 'rm -rf "$SUITE_TMP"' EXIT

# xargs (BSD and GNU alike) bounds the concurrency without `wait -n`, which the
# macOS /bin/bash 3.2 lacks. The child always exits 0: a failure is recorded as
# a marker file, so xargs never stops early and every test reports. Each file's
# elapsed seconds are kept, so a CI log shows where a shard's time went (#756).
printf '%s\0' "${test_files[@]}" |
  xargs -0 -n 1 -P "$jobs" bash -c '
    name="$(basename "$1")"
    home="$(mktemp -d "$SUITE_TMP/home.XXXXXX")"
    tmpdir="$(mktemp -d "$SUITE_TMP/tmp.XXXXXX")"
    start="$(date +%s)"
    HOME="$home" TMPDIR="$tmpdir" bash "$1" >"$SUITE_TMP/$name.log" 2>&1 || : >"$SUITE_TMP/$name.failed"
    echo "$(($(date +%s) - start))" >"$SUITE_TMP/$name.seconds"
  ' run-test

failed=""
for test_file in "${test_files[@]}"; do
  name="$(basename "$test_file")"
  cat "$SUITE_TMP/$name.log"
  [[ ! -e "$SUITE_TMP/$name.failed" ]] || failed="$failed $name"
done

echo "test file times (seconds, slowest first):"
for test_file in "${test_files[@]}"; do
  name="$(basename "$test_file")"
  printf '%6s %s\n' "$(cat "$SUITE_TMP/$name.seconds")" "$name"
done | sort -rn

if [[ -n "$failed" ]]; then
  echo "failed:$failed" >&2
  exit 1
fi
