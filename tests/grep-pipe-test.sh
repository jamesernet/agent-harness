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

# A pipe (not half of ||), then grep whose options, before its first other word, include -q
# (alone or among other short flags), --quiet or --silent.
quiet_pipe='(^|[^|])\|[[:space:]]*grep([[:space:]]+-[-[:alnum:]]+)*[[:space:]]+(-[[:alnum:]]*q[[:alnum:]]*|--quiet|--silent)([[:space:]]|$)'

# The pattern must find the shapes it is for and leave the safe ones alone,
# or an empty result below proves nothing.
for bad in "printf '%s\n' \"\$x\" | grep -q foo" 'cmd | grep -Fxq "$n" && continue' \
  'cmd|grep -qE "a|b"' 'cmd | grep --quiet foo' "! cmd | grep -E -q '^x'"; do
  grep -Eq "$quiet_pipe" <<<"$bad" || fail "the check misses: $bad"
done
for good in 'grep -q foo <<<"$x"' 'cmd | grep foo >/dev/null' 'grep -q foo "$file" | tee log' \
  'cmd | grep -v quiet' 'a || grep -q x "$f"' "[[ \"\$(cmd | grep -c 'x :')\" -eq 2 ]]"; do
  if grep -Eq "$quiet_pipe" <<<"$good"; then fail "the check flags a safe line: $good"; fi
done

found=""
while IFS= read -r -d '' file; do
  [[ -f "$SRC/$file" ]] || continue
  [[ "$file" != tests/grep-pipe-test.sh ]] || continue # its examples above
  grep -q 'pipefail' "$SRC/$file" || continue
  hits="$(grep -nE "$quiet_pipe" "$SRC/$file" || true)"
  [[ -z "$hits" ]] || found+="$(sed "s|^|$file:|" <<<"$hits")"$'\n'
done < <(git -C "$SRC" ls-files -z -- bin tests)

[[ -z "$found" ]] || fail "a pipe into a quiet grep under pipefail; read the comment at the top of this test:
$found"

echo "grep pipe tests: passed"
