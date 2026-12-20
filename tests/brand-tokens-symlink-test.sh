#!/usr/bin/env bash
# The site-visual-baseline scripts run their command line when reached through
# a symlinked directory, as a clone under /tmp or mktemp -d is on macOS (#411).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
if ! command -v node >/dev/null 2>&1; then
  echo "brand-token symlink tests: skipped (no node)"
  [[ -z "${CI:-}" ]] || exit 1
  exit 0
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/brand-symlink.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
ln -s "$ROOT" "$tmp/link"
PACK="$tmp/link/skills/site-visual-baseline/scripts"
fail=0

# expect <label> <wanted exit status> <command...>
expect() {
  local label=$1 want=$2 got=0
  shift 2
  "$@" >"$tmp/out" 2>&1 || got=$?
  if [[ $got -ne $want ]]; then
    echo "FAIL: $label: exit $got, want $want"
    sed 's/^/  /' "$tmp/out"
    fail=1
  fi
}

expect "runtime.mjs --bogus" 2 node "$PACK/runtime.mjs" --bogus
expect "runtime.mjs --path" 0 node "$PACK/runtime.mjs" --path
if [[ ! -s $tmp/out ]]; then
  echo "FAIL: runtime.mjs --path printed nothing"
  fail=1
fi
expect "runtime.mjs --check with no runtime" 1 \
  env BRAND_TOKENS_RUNTIME="$tmp/empty" node "$PACK/runtime.mjs" --check

# Imported from a process whose argument names no file, the module loads.
expect "runtime.mjs imported with an argument that is not a file" 0 \
  node --input-type=module -e "await import('$PACK/runtime.mjs')" not-a-file

# Outside CI, the brand-token test skips when the runtime is missing.
expect "brand-tokens-test.sh with no runtime, outside CI" 0 \
  env -u CI BRAND_TOKENS_RUNTIME="$tmp/empty" bash "$tmp/link/tests/brand-tokens-test.sh"
if ! grep -q 'skipped' "$tmp/out"; then
  echo "FAIL: brand-tokens-test.sh did not skip"
  sed 's/^/  /' "$tmp/out"
  fail=1
fi

# brand-tokens.mjs loads the runtime before it reads its arguments.
if node "$ROOT/skills/site-visual-baseline/scripts/runtime.mjs" --check >/dev/null 2>&1; then
  expect "brand-tokens.mjs with no arguments" 2 node "$PACK/brand-tokens.mjs"
  expect "brand-tokens.mjs imported with an argument that is not a file" 0 \
    node --input-type=module -e "await import('$PACK/brand-tokens.mjs')" not-a-file
elif [[ -n ${CI:-} ]]; then
  echo "FAIL: brand-token runtime missing in CI"
  fail=1
else
  echo "brand-tokens.mjs check: skipped (run node skills/site-visual-baseline/scripts/runtime.mjs --install)"
fi

[[ $fail -eq 0 ]] || exit 1
echo "brand-token symlink tests: passed"
