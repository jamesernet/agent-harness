#!/usr/bin/env bash
# bin/check-pr-body.sh: a pull request body names an issue in this repository,
# or says why there is none (R5, #236).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$SCRIPT_DIR/../bin/check-pr-body.sh"
REPO="acme/widgets"
fail=0

expect() {
  local want="$1" body="$2" out rc=0
  out="$(printf '%s' "$body" | "$CHECK" "$REPO" 2>&1)" || rc=$?
  if [[ "$want" == pass && "$rc" -ne 0 ]]; then
    printf 'expected pass, got rc=%s for body: %q\n%s\n' "$rc" "$body" "$out" >&2
    fail=1
  elif [[ "$want" == fail && "$rc" -ne 1 ]]; then
    printf 'expected rc=1, got rc=%s for body: %q\n' "$rc" "$body" >&2
    fail=1
  fi
}

# Closing keywords, in any case, with or without a colon.
expect pass 'Closes #12'
expect pass 'fixes #3'
expect pass 'RESOLVES #7'
expect pass 'Resolved: #7'
expect pass 'close #1'
expect pass 'This fixes #5.'
expect pass $'Some context.\r\n\r\nFixes #236\r\n'
expect pass 'Closes acme/widgets#5'
# Part of, and an issue URL in this repository.
expect pass 'Part of #236'
expect pass 'part of #236, the R5 check'
expect pass 'See https://github.com/acme/widgets/issues/236 for context'
# The explicit way out.
expect pass 'No issue: typo in a comment'
expect pass $'Small fix.\n  no issue: one-word rename'

# Nothing links an issue.
expect fail ''
expect fail 'A change with no link.'
expect fail 'Related to #12'
expect fail '#12'
expect fail 'Closes #'
expect fail 'prefixes #5'
expect fail 'unresolved #4'
expect fail 'Closes other/repo#5'
expect fail 'https://github.com/other/repo/issues/5'
expect fail 'https://github.com/acme/widgets/pull/5'
expect fail 'https://github.com/acme/widgetsX/issues/5'
# A '.' in the repository name matches only a '.'.
for body in 'Closes acme/site.io#3' 'https://github.com/acme/site.io/issues/3'; do
  rc=0
  printf '%s' "$body" | "$CHECK" acme/site.io >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || {
    echo "expected pass for a dotted repository: $body" >&2
    fail=1
  }
done
for body in 'Closes acme/siteXio#3' 'https://github.com/acme/siteXio/issues/3'; do
  rc=0
  printf '%s' "$body" | "$CHECK" acme/site.io >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 1 ]] || {
    echo "expected rc=1 for a near-miss repository: $body" >&2
    fail=1
  }
done

# A way out needs a reason, on a line of its own.
expect fail 'No issue:'
expect fail $'No issue:   \r\n'
expect fail 'There is No issue: here'

# The failure names every accepted form.
out="$(printf 'nothing' | "$CHECK" "$REPO" 2>&1)" || true
for form in 'Closes #N' 'Part of #N' "https://github.com/$REPO/issues/N" 'No issue: <reason>'; do
  grep -qF "$form" <<<"$out" || {
    printf 'failure message does not name %s:\n%s\n' "$form" "$out" >&2
    fail=1
  }
done

# A missing repository argument is a usage error, not a pass.
rc=0
printf 'Closes #1' | "$CHECK" >/dev/null 2>&1 || rc=$?
[[ "$rc" -eq 2 ]] || {
  echo "expected rc=2 without a repository, got $rc" >&2
  fail=1
}

[[ "$fail" -eq 0 ]] || exit 1
echo "pr-body check: passed"
