#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-shard-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# The "unset" case below must not inherit a shard from whoever runs this file.
unset TESTS_SHARD

fail() {
  echo "run shard test: $*" >&2
  exit 1
}

mkdir -p "$tmp/suite"
cp "$SRC/tests/run.sh" "$tmp/suite/run.sh"
# Five probes, each marking that it ran. The last one fails, so a shard that
# holds it must exit non-zero and name it.
for name in a b c d e; do
  cat >"$tmp/suite/$name-test.sh" <<'EOF'
#!/usr/bin/env bash
: >"$SHARD_RAN/$(basename "$0")"
EOF
done
printf 'exit 1\n' >>"$tmp/suite/e-test.sh"

# Runs the suite with TESTS_SHARD set to $1 (unset when $1 is "-"), and prints
# its exit status, then the names of the tests that ran, then the path of the
# runner's output.
run_shard() {
  local ran="$tmp/ran.$RANDOM$RANDOM" status=0
  mkdir "$ran"
  if [[ "$1" == - ]]; then
    SHARD_RAN="$ran" bash "$tmp/suite/run.sh" >"$ran.out" 2>&1 || status=$?
  else
    SHARD_RAN="$ran" TESTS_SHARD="$1" bash "$tmp/suite/run.sh" >"$ran.out" 2>&1 || status=$?
  fi
  printf '%s\n' "$status"
  (cd "$ran" && shopt -s nullglob && for f in *-test.sh; do printf "%s " "$f"; done)
  echo
  printf '%s\n' "$ran.out"
}

all='a-test.sh b-test.sh c-test.sh d-test.sh e-test.sh '

for value in - 1/1; do
  out="$(run_shard "$value")"
  [[ "$(sed -n 2p <<<"$out")" == "$all" ]] || fail "TESTS_SHARD=$value did not run every test: $out"
  [[ "$(sed -n 1p <<<"$out")" -ne 0 ]] || fail "TESTS_SHARD=$value passed with a failing test"
  # After the suite, each file that ran is listed with its elapsed seconds.
  log="$(sed -n 3p <<<"$out")"
  grep -q '^test file times' "$log" || fail "TESTS_SHARD=$value printed no file times"
  for name in $all; do
    grep -Eq "^ *[0-9]+ $name\$" "$log" || fail "TESTS_SHARD=$value printed no time for $name"
  done
done

one="$(run_shard 1/2)"
two="$(run_shard 2/2)"
ran_one="$(sed -n 2p <<<"$one")"
ran_two="$(sed -n 2p <<<"$two")"
[[ -n "${ran_one// /}" && -n "${ran_two// /}" ]] || fail "a shard ran nothing: 1/2 [$ran_one] 2/2 [$ran_two]"
union="$(printf '%s\n' $ran_one $ran_two | LC_ALL=C sort | tr '\n' ' ')"
[[ "$union" == "$all" ]] || fail "shards 1/2 and 2/2 did not cover every test once: [$ran_one] [$ran_two]"
dupes="$(printf '%s\n' $ran_one $ran_two | LC_ALL=C sort | uniq -d)"
[[ -z "$dupes" ]] || fail "a test ran in both shards: $dupes"

# The shard holding the failing probe fails and names it; the other passes.
for out in "$one" "$two"; do
  if [[ "$(sed -n 2p <<<"$out")" == *e-test.sh* ]]; then
    [[ "$(sed -n 1p <<<"$out")" -ne 0 ]] || fail "the shard with the failing test passed"
    grep -q 'failed: e-test.sh' "$(sed -n 3p <<<"$out")" || fail "the failing shard did not name e-test.sh"
  else
    [[ "$(sed -n 1p <<<"$out")" -eq 0 ]] || fail "a shard without the failing test failed: $out"
  fi
done

# Without a slow-tests list, files are dealt in glob order, snaking across the
# shards: a b c d e go to shards 1 2 2 1 1.
[[ "$ran_one" == 'a-test.sh d-test.sh e-test.sh ' ]] || fail "shard 1/2 without a list ran [$ran_one]"
[[ "$ran_two" == 'b-test.sh c-test.sh ' ]] || fail "shard 2/2 without a list ran [$ran_two]"

# Listed slow files are dealt first, in the list's order. Comments, blank
# lines, names that do not exist, names that are not test files and repeats
# are skipped. The order d c a b e goes to shards 1 2 2 1 1.
printf '%s\n' '# slowest first' 'd-test.sh' '' 'missing-test.sh' 'run.sh' 'c-test.sh' 'd-test.sh' >"$tmp/suite/slow-tests.txt"
listed_one="$(sed -n 2p <<<"$(run_shard 1/2)")"
listed_two="$(sed -n 2p <<<"$(run_shard 2/2)")"
[[ "$listed_one" == 'b-test.sh d-test.sh e-test.sh ' ]] || fail "shard 1/2 with a list ran [$listed_one]"
[[ "$listed_two" == 'a-test.sh c-test.sh ' ]] || fail "shard 2/2 with a list ran [$listed_two]"
[[ "$(sed -n 2p <<<"$(run_shard 1/1)")" == "$all" ]] || fail "TESTS_SHARD=1/1 with a list did not run every test"
rm "$tmp/suite/slow-tests.txt"

# Every file the real list names exists, so a rename cannot quietly drop it.
while IFS= read -r name; do
  [[ -n "$name" && "$name" != \#* ]] || continue
  [[ "$name" == *-test.sh && -f "$SRC/tests/$name" ]] || fail "tests/slow-tests.txt names $name, which is not a test file in tests/"
done <"$SRC/tests/slow-tests.txt"

for value in 0/2 3/2 1/0 2 abc 1/2/3; do
  out="$(run_shard "$value")"
  [[ "$(sed -n 1p <<<"$out")" -ne 0 ]] || fail "TESTS_SHARD='$value' was accepted"
  [[ -z "$(sed -n 2p <<<"$out" | tr -d ' ')" ]] || fail "TESTS_SHARD='$value' ran tests: $out"
  ! grep -q '^test file times' "$(sed -n 3p <<<"$out")" || fail "TESTS_SHARD='$value' printed file times"
done

echo "test runner shards: passed"
