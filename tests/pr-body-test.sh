#!/usr/bin/env bash
# bin/check-pr-body.sh: a pull request body names an issue in this repository,
# or says why there is none (R5, #236), a change to code ships a test
# change, or says why not (R3, #234), and a change that trips a decision-record
# trigger names its ADR, or says why there is none (R6, #237).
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

# R3: with the changed paths, a change under bin/ or a skill's scripts/ needs
# a change under tests/, or a line `No test: <reason>`.
paths="$(mktemp)"
trap 'rm -f "$paths"' EXIT
expect_changed() {
  local want="$1" body="$2" out rc=0
  shift 2
  printf '%s\n' "$@" >"$paths"
  out="$(printf '%s' "$body" | "$CHECK" "$REPO" "$paths" 2>&1)" || rc=$?
  if [[ "$want" == pass && "$rc" -ne 0 ]]; then
    printf 'expected pass, got rc=%s for body %q and paths %s\n%s\n' "$rc" "$body" "$*" "$out" >&2
    fail=1
  elif [[ "$want" == fail && "$rc" -ne 1 ]]; then
    printf 'expected rc=1, got rc=%s for body %q and paths %s\n' "$rc" "$body" "$*" >&2
    fail=1
  fi
}

# A code change with a test change passes.
expect_changed pass 'Fixes #1' bin/check-pr-body.sh tests/pr-body-test.sh
expect_changed pass 'Fixes #1' skills/grab/scripts/x.sh tests/grab-test.sh
# A code change with no test change fails, at any depth under a skill.
expect_changed fail 'Fixes #1' bin/check-pr-body.sh
expect_changed fail 'Fixes #1' bin/lib/policy.sh README.md
expect_changed fail 'Fixes #1' skills/site-visual-baseline/scripts/brand-tokens.mjs
expect_changed fail 'Fixes #1' skills/a/references/scripts/b.py
# The same with a `No test:` line passes; the line needs a reason.
expect_changed pass $'Fixes #1\nNo test: a comment-only change' bin/check-pr-body.sh
expect_changed pass $'Fixes #1\r\n  no test: rename only\r\n' bin/lib/policy.sh
expect_changed fail $'Fixes #1\nNo test:' bin/check-pr-body.sh
expect_changed fail $'Fixes #1\nThere is No test: here' bin/check-pr-body.sh
# Documentation and other paths need no test; near-miss names are not code or
# tests.
expect_changed pass 'Fixes #1' skills/create-motion/SKILL.md docs/agentic-operating-principles.md
expect_changed pass 'Fixes #1' binx/tool.sh skills/a/scripts.md
expect_changed fail 'Fixes #1' bin/tool.sh testsuite/tool-test.sh
expect_changed fail 'Fixes #1' bin/tool.sh skills/a/tests/tool-test.sh
expect_changed pass 'Fixes #1' ''
# Git quotes a path with unusual characters; the quote does not hide it.
expect_changed fail 'Fixes #1' '"bin/caf\303\251.sh"'
expect_changed pass 'Fixes #1' '"bin/caf\303\251.sh"' '"tests/caf\303\251-test.sh"'
# R5 still applies, and a body that breaks both names both.
expect_changed fail 'No test: docs' tests/pr-body-test.sh
out="$(printf 'nothing' | {
  printf '%s\n' bin/tool.sh >"$paths"
  "$CHECK" "$REPO" "$paths"
} 2>&1)" || true
for want in '(R5)' '(R3)' 'bin/tool.sh' 'No test: <reason>'; do
  grep -qF "$want" <<<"$out" || {
    printf 'a body breaking R5 and R3 does not name %s:\n%s\n' "$want" "$out" >&2
    fail=1
  }
done
# A path list that cannot be read is a usage error, not a pass.
rc=0
printf 'Fixes #1' | "$CHECK" "$REPO" "$paths.missing" >/dev/null 2>&1 || rc=$?
[[ "$rc" -eq 2 ]] || {
  echo "expected rc=2 for an unreadable path list, got $rc" >&2
  fail=1
}

# R6: with the base's top-level directories as well, a change to
# vendor.lock.json or a new top-level directory needs the body to name an
# ADR-NNN, or a line `No ADR: <reason>`.
dirs="$(mktemp)"
trap 'rm -f "$paths" "$dirs"' EXIT
expect_decision() {
  local want="$1" body="$2" base="$3" out rc=0
  shift 3
  tr ' ' '\n' <<<"$base" >"$dirs"
  printf '%s\n' "$@" >"$paths"
  out="$(printf '%s' "$body" | "$CHECK" "$REPO" "$paths" "$dirs" 2>&1)" || rc=$?
  if [[ "$want" == pass && "$rc" -ne 0 ]]; then
    printf 'expected pass, got rc=%s for body %q, base %s and paths %s\n%s\n' "$rc" "$body" "$base" "$*" "$out" >&2
    fail=1
  elif [[ "$want" == fail && "$rc" -ne 1 ]]; then
    printf 'expected rc=1, got rc=%s for body %q, base %s and paths %s\n' "$rc" "$body" "$base" "$*" >&2
    fail=1
  fi
}
base='bin docs skills tests vendor'

# Trigger: any change to vendor.lock.json, with and without the escape.
expect_decision fail 'Fixes #1' "$base" vendor.lock.json
expect_decision pass $'Fixes #1\nRecords ADR-007 (#300).' "$base" vendor.lock.json
expect_decision pass 'Fixes #1, per adr-12' "$base" vendor.lock.json
expect_decision pass $'Fixes #1\nNo ADR: a patch bump inside the pinned major' "$base" vendor.lock.json
expect_decision fail $'Fixes #1\nNo ADR:' "$base" vendor.lock.json
expect_decision fail $'Fixes #1\nAn ADR-NNN will follow' "$base" vendor.lock.json
expect_decision fail $'Fixes #1\nsee ADR-007x' "$base" vendor.lock.json
expect_decision pass 'Fixes #1' "$base" vendor/upstream/vendor.lock.json
# Trigger: a new top-level directory, with and without the escape.
expect_decision fail 'Fixes #1' "$base" agents/README.md
expect_decision pass $'Fixes #1\nADR-009 (#301) places agents at the top level' "$base" agents/README.md
expect_decision pass $'Fixes #1\nNo ADR: a scratch area the next change removes' "$base" agents/README.md
expect_decision fail 'Fixes #1' "$base" '"agents/caf\303\251.md"'
expect_decision pass 'Fixes #1' "$base" docs/new-topic/page.md NOTICE.md
expect_decision fail 'Fixes #1' "$base" doc/x.md
expect_decision pass 'Fixes #1' "$base \"caf\303\251\"" '"caf\303\251/x.md"'
expect_decision pass 'Fixes #1' "$base" ''
# Without the base's directories only the path triggers apply.
expect_changed pass 'Fixes #1' agents/README.md
expect_changed fail 'Fixes #1' vendor.lock.json
# A body that breaks R6 says which trigger.
out="$(printf 'Fixes #1' | {
  printf '%s\n' vendor.lock.json agents/x.md >"$paths"
  tr ' ' '\n' <<<"$base" >"$dirs"
  "$CHECK" "$REPO" "$paths" "$dirs"
} 2>&1)" || true
for want in '(R6)' 'vendor.lock.json' 'new top-level directory: agents' 'No ADR: <reason>'; do
  grep -qF "$want" <<<"$out" || {
    printf 'an R6 failure does not name %s:\n%s\n' "$want" "$out" >&2
    fail=1
  }
done
# A base-directory list that cannot be read is a usage error.
rc=0
printf 'Fixes #1' | "$CHECK" "$REPO" "$paths" "$dirs.missing" >/dev/null 2>&1 || rc=$?
[[ "$rc" -eq 2 ]] || {
  echo "expected rc=2 for an unreadable directory list, got $rc" >&2
  fail=1
}

# Probe line (#483): a change to a probed skill's files -- the skills named in
# tests/skill-scenarios/cases.json, each with its SKILL.md, its other top-level
# Markdown files and its DEPENDS_ON entries -- needs `Probe: <skill> N/M,
# <model>` for each probed skill it changes, or `No probe: <reason>`. M is the
# number of cases a probe of that skill sends (#492), read here the way the
# check reads it, so a new case does not break these tests.
EVAL="$SCRIPT_DIR/skill-scenarios/evaluate.py"
count() { { PYTHONDONTWRITEBYTECODE=1 python3 "$EVAL" counts || true; } | awk -F'\t' -v s="$1" '$1 == s { print $2 }'; }
g="$(count grab)" d="$(count diagnose-bugs)" r="$(count review-merge-queue)" s="$(count start-a-session)"
for n in "$g" "$d" "$r" "$s"; do
  [[ "$n" =~ ^[1-9][0-9]*$ ]] || {
    printf 'evaluate.py counts gave no case count for a probed skill: %q\n' "$n" >&2
    exit 1
  }
done
expect_changed fail 'Fixes #1' skills/grab/SKILL.md
expect_changed pass "Fixes #1"$'\n'"Probe: grab $g/$g, sonnet" skills/grab/SKILL.md
expect_changed pass "Fixes #1"$'\n'"Probe: grab $((g - 1))/$g, gpt-6.1-sol" skills/grab/SKILL.md
expect_changed pass "Fixes #1"$'\r\n'"  probe: grab $g/$g, haiku"$'\r\n' skills/grab/SKILL.md
expect_changed pass $'Fixes #1\nNo probe: wording only, no decision changes' skills/grab/SKILL.md
# A line needs its skill, a result and a model; a reason-less way out fails.
expect_changed fail $'Fixes #1\nNo probe:' skills/grab/SKILL.md
expect_changed fail $'Fixes #1\nThere is No probe: here' skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: diagnose-bugs $d/$d, sonnet" skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: grab $g/$g" skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: grab $((g + 1))/$g, sonnet" skills/grab/SKILL.md
expect_changed fail $'Fixes #1\nProbe: grab 0/0, sonnet' skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: grabber $g/$g, sonnet" skills/grab/SKILL.md
# The total is the skill's case count (#492): one more or one fewer fails, and
# so does the 0/1 that passed before.
expect_changed fail "Fixes #1"$'\n'"Probe: grab $((g + 1))/$((g + 1)), sonnet" skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: grab $((g - 1))/$((g - 1)), sonnet" skills/grab/SKILL.md
expect_changed fail $'Fixes #1\nProbe: grab 0/1, x' skills/grab/SKILL.md
# A number past the shell's arithmetic, which would wrap round to the count or
# to 0, fails rather than wrapping.
big="$(python3 -c "print(2**64 + $g)")" zero="$(python3 -c "print(2**64)")"
expect_changed fail "Fixes #1"$'\n'"Probe: grab $g/$big, sonnet" skills/grab/SKILL.md
expect_changed fail "Fixes #1"$'\n'"Probe: grab $zero/$g, sonnet" skills/grab/SKILL.md
# A line with the right total counts even beside one with a wrong total.
expect_changed pass "Fixes #1"$'\n'"Probe: grab 0/1, x"$'\n'"Probe: grab $g/$g, sonnet" skills/grab/SKILL.md
# One line for each probed skill the change touches.
expect_changed fail "Fixes #1"$'\n'"Probe: grab $g/$g, sonnet" skills/grab/SKILL.md skills/diagnose-bugs/SKILL.md
expect_changed pass "Fixes #1"$'\n'"Probe: grab $g/$g, sonnet"$'\n'"Probe: diagnose-bugs $d/$d, sonnet" skills/grab/SKILL.md skills/diagnose-bugs/SKILL.md
# The skill's other top-level Markdown, a DEPENDS_ON file, and a skill that
# names another skill's file each count.
expect_changed fail 'Fixes #1' skills/review-merge-queue/BRIEF.md
expect_changed fail 'Fixes #1' rules/behavioral-guidelines.md
expect_changed pass "Fixes #1"$'\n'"Probe: review-merge-queue $r/$r, sonnet" rules/behavioral-guidelines.md
expect_changed fail "Fixes #1"$'\n'"Probe: review-merge-queue $r/$r, sonnet" skills/review-merge-queue/SKILL.md
expect_changed pass "Fixes #1"$'\n'"Probe: review-merge-queue $r/$r, sonnet"$'\n'"Probe: start-a-session $s/$s, sonnet" skills/review-merge-queue/SKILL.md
# A deleted top-level Markdown file (absent from the head's list) counts too.
expect_changed fail 'Fixes #1' skills/review-merge-queue/OLD-NOTES.md
expect_changed pass "Fixes #1"$'\n'"Probe: review-merge-queue $r/$r, sonnet"$'\n'"Probe: start-a-session $s/$s, sonnet" skills/review-merge-queue/OLD-NOTES.md
expect_changed fail 'Fixes #1' '"skills/grab/GONE.md"'
expect_changed pass 'Fixes #1' skills/grab/references/GONE.md skills/create-motion/GONE.md
# An unprobed skill, a probed skill's subdirectory, and other paths pass.
expect_changed pass 'Fixes #1' skills/create-motion/SKILL.md
expect_changed pass 'Fixes #1' skills/grab/agents/openai.yaml docs/x.md
expect_changed pass 'Fixes #1' skills/grab/notes.txt
# The failure names the skill and the way out.
out="$(printf 'Fixes #1' | {
  printf '%s\n' skills/grab/SKILL.md >"$paths"
  "$CHECK" "$REPO" "$paths"
} 2>&1)" || true
for want in '(R7)' 'grab' 'skills/grab/SKILL.md' 'Probe: <skill> <passed>/<total>, <model>' 'No probe: <reason>'; do
  grep -qF -- "$want" <<<"$out" || {
    printf 'a probe-line failure does not name %s:\n%s\n' "$want" "$out" >&2
    fail=1
  }
done
# A wrong total is named with the skill, the total given and the count
# expected.
out="$(printf '%s' "Fixes #1"$'\n'"Probe: grab $((g + 1))/$((g + 1)), sonnet" | {
  printf '%s\n' skills/grab/SKILL.md >"$paths"
  "$CHECK" "$REPO" "$paths"
} 2>&1)" || true
grep -qF -- "wrong total: grab $((g + 1)), expected $g" <<<"$out" || {
  printf 'a wrong probe total is not named with its expected count:\n%s\n' "$out" >&2
  fail=1
}
out="$(printf 'Fixes #1' | {
  printf '%s\n' skills/grab/SKILL.md >"$paths"
  "$CHECK" "$REPO" "$paths"
} 2>&1)" || true
# A file both listed by the evaluator and matched as a top-level file is
# named once.
[[ "$(grep -cF -- 'grab: skills/grab/SKILL.md' <<<"$out")" -eq 1 ]] || {
  printf 'a probe-line failure names skills/grab/SKILL.md more than once:\n%s\n' "$out" >&2
  fail=1
}
# Counts that cannot be read stop the check with 2, never a pass: the copy of
# the check below finds a stub evaluator beside it, whose counts list grab 1
# and then fail, list no skill, or give grab 0. Trusted, each would pass one of
# the two lines.
stub="$(mktemp -d)"
trap 'rm -f "$paths" "$dirs"; rm -rf "$stub"' EXIT
mkdir -p "$stub/bin" "$stub/tests/skill-scenarios"
cp "$CHECK" "$stub/bin/check-pr-body.sh"
cat >"$stub/tests/skill-scenarios/evaluate.py" <<'PY'
import os, sys
if sys.argv[1] == "files":
    print("grab\tskills/grab/SKILL.md")
elif os.environ["STUB_COUNTS"] == "fail":
    print("grab\t1")
    sys.exit(1)
elif os.environ["STUB_COUNTS"] == "zero":
    print("grab\t0")
PY
printf '%s\n' skills/grab/SKILL.md >"$paths"
for how in fail none zero; do
  rc=0
  printf 'Fixes #1\nProbe: grab 0/0, m\nProbe: grab 1/1, m' | STUB_COUNTS="$how" "$stub/bin/check-pr-body.sh" "$REPO" "$paths" >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 2 ]] || {
    printf 'counts that %s gave rc=%s, not 2\n' "$how" "$rc" >&2
    fail=1
  }
done
# Without the changed paths there is nothing to check.
expect pass 'Fixes #1'

[[ "$fail" -eq 0 ]] || exit 1
echo "pr-body check: passed"
