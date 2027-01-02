#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-runner-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# Canonical, so the // check below judges only what the runner adds.
tmp="$(cd "$tmp" && pwd -P)"
mkdir -p "$tmp/suite" "$tmp/caller" "$tmp/xdg" "$tmp/template"
cp "$SRC/tests/run.sh" "$tmp/suite/run.sh"
printf '[test]\nexternal = unsafe\n[init]\ntemplateDir = %s\n' "$tmp/template" >"$tmp/global"
cp "$tmp/global" "$tmp/global-before"
touch "$tmp/template/inherited-template"
mkdir -p "$tmp/caller-tmp"
export RUN_ENVIRONMENT_LOG="$tmp/probe-home" RUN_ENVIRONMENT_REPO="$tmp/probe-repo"
export RUN_ENVIRONMENT_TMP="$tmp/probe-tmp"
cat >"$tmp/suite/probe-test.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if git config --get test.external >/dev/null; then
  echo 'test runner inherited caller Git configuration' >&2
  exit 1
fi
printf '%s\n' "$HOME" >"$RUN_ENVIRONMENT_LOG"
# A test that makes a directory and never removes it, as many do (#842).
mktemp -d "${TMPDIR:-/tmp}/probe-leftover.XXXXXX" >"$RUN_ENVIRONMENT_TMP"
git init -q "$RUN_ENVIRONMENT_REPO"
[[ ! -e "$RUN_ENVIRONMENT_REPO/.git/inherited-template" ]]
git config --global test.local fixture
[[ "$(git config --global test.local)" == fixture ]]
EOF
HOME="$tmp/caller" TMPDIR="$tmp/caller-tmp/" XDG_CONFIG_HOME="$tmp/xdg" GIT_CONFIG_GLOBAL="$tmp/global" \
  bash "$tmp/suite/run.sh"
cmp -s "$tmp/global" "$tmp/global-before"
[[ "$(cat "$RUN_ENVIRONMENT_LOG")" != "$tmp/caller" ]]
[[ ! -d "$(cat "$RUN_ENVIRONMENT_LOG")" ]]
# Each test gets a TMPDIR inside the suite directory, so what it leaves there
# goes with the suite, and the caller's temp directory is left as it was (#842).
leftover="$(cat "$RUN_ENVIRONMENT_TMP")"
[[ "$leftover" == "$tmp/caller-tmp/harness-suite."*/*/* ]] || {
  echo "a test's temp directory was made outside the suite directory: $leftover" >&2
  exit 1
}
[[ "$leftover" != *//* ]] || {
  echo "a test's TMPDIR carries a // from the caller's trailing slash: $leftover" >&2
  exit 1
}
[[ ! -e "$leftover" ]] || {
  echo "a test's temp directory outlived the suite: $leftover" >&2
  exit 1
}
[[ -z "$(ls -A "$tmp/caller-tmp")" ]] || {
  echo "the suite left files in the caller's TMPDIR: $(ls -A "$tmp/caller-tmp")" >&2
  exit 1
}
echo "test runner environment isolation: passed"
