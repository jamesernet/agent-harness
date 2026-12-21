#!/usr/bin/env bash
set -euo pipefail

# No script that sets pipefail pipes into a quiet grep (#471).
#
# `producer | grep -q pattern` stops reading at the first match. A producer
# still writing then gets a broken pipe and exits non-zero, and pipefail makes
# that the pipeline's status: a match reads as no match. It depends on output
# size and timing, so it fails now and then, not every run. It failed main CI at
# e9c2963 in git-hook-test.sh.
#
# Write `grep -q pattern <<<"$text"` for text already in a variable, or
# `producer | grep pattern >/dev/null` for a command's output: grep then reads
# to the end, and nothing is left writing into a closed pipe.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

fail() {
  echo "grep pipe test failed: $*" >&2
  exit 1
}

# A pipe or |& (not half of ||), then grep, egrep or fgrep, by name or path and
# after any VAR=value or `command` prefix, whose options before its first other
# word include -q (alone or among other short flags), --quiet or --silent.
quiet_pipe='(^|[^|])\|&?[[:space:]]*(([[:alpha:]_][[:alnum:]_]*=[^[:space:]]*|command)[[:space:]]+)*\\?([^[:space:]|;&]*/)?[ef]?grep([[:space:]]+-[-[:alnum:]=]+)*[[:space:]]+(-[[:alnum:]]*q[[:alnum:]]*|--quiet|--silent)([[:space:]]|$)'

# Print each line of stdin that matches, numbered; a line ending in a pipe is
# joined to the next first, so a pipe split across lines is read as one.
scan() {
  awk '{ if (buf == "") start = NR; buf = buf (buf == "" ? "" : " ") $0 }
       buf ~ /(^|[^|])\|&?[[:space:]]*$/ { next }
       { print start ":" buf; buf = "" }
       END { if (buf != "") print start ":" buf }' |
    grep -E "$quiet_pipe" || true
}

# The check must find the shapes it is for and leave the safe ones alone, or an
# empty result below proves nothing.
for bad in "printf '%s\n' \"\$x\" | grep -q foo" 'cmd | grep -Fxq "$n" && continue' \
  'cmd|grep -qE "a|b"' 'cmd | grep --quiet foo' "! cmd | grep -E -q '^x'" \
  $'cmd |\n  grep -q foo' $'cmd |&\n  grep -q foo' 'cmd | LC_ALL=C grep -q foo' \
  'cmd | command grep -q foo' 'cmd | /usr/bin/grep -q foo' 'cmd | \grep -q foo' \
  'cmd |& grep -q foo' 'cmd | egrep -q foo' 'cmd | fgrep -q foo' \
  'cmd | grep --max-count=1 -q foo'; do
  [[ -n "$(scan <<<"$bad")" ]] || fail "the check misses: $bad"
done
for good in 'grep -q foo <<<"$x"' 'cmd | grep foo >/dev/null' 'grep -q foo "$file" | tee log' \
  'cmd | grep -v quiet' 'a || grep -q x "$f"' "[[ \"\$(cmd | grep -c 'x :')\" -eq 2 ]]" \
  $'cmd |\n  grep foo >/dev/null' $'a ||\n  grep -q x "$f"'; do
  [[ -z "$(scan <<<"$good")" ]] || fail "the check flags a safe line: $good"
done

found=""
while IFS= read -r -d '' file; do
  [[ -f "$SRC/$file" ]] || continue
  [[ "$file" != tests/grep-pipe-test.sh ]] || continue # its examples above
  grep -q 'pipefail' "$SRC/$file" || continue
  hits="$(scan <"$SRC/$file")"
  [[ -z "$hits" ]] || found+="$(sed "s|^|$file:|" <<<"$hits")"$'\n'
done < <(git -C "$SRC" ls-files -z -- bin tests)

[[ -z "$found" ]] || fail "a pipe into a quiet grep under pipefail; read the comment at the top of this test:
$found"

echo "grep pipe tests: passed"
