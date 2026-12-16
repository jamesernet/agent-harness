#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-rule-restatement.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
export GIT_CONFIG_NOSYSTEM=1
# Keep the real CLI's env-bash shebang on the interpreter running this test.
mkdir "$tmp/interpreter"
ln -s "$BASH" "$tmp/interpreter/bash"
export PATH="$tmp/interpreter:$PATH"

harness="$tmp/harness"
repo="$tmp/project with spaces"
mkdir -p "$harness" "$repo"
copy_source_tree "$SRC" "$harness" bin rules
CLI="$harness/bin/agent-harness"
rule="$harness/rules/restatement-fixture.md"
awk 'BEGIN { for (i = 1; i <= 30; i++) printf "r7word%02d%s", i, (i == 30 ? "\n" : " ") }' >"$rule"
git -C "$repo" init -q -b main
printf '%s\n' '{"schemaVersion":1,"profile":"personal","hooks":"unmanaged","briefs":"tracker","claudeImport":false}' >"$repo/.llmctx.json"
printf '%s\n' '# Project instructions' >"$repo/AGENTS.md"

fail() {
  echo "rule restatement test failed: $*" >&2
  exit 1
}

"$CLI" repo diff "$repo" --json >"$tmp/baseline.json" || fail "baseline was not compliant"
jq -e '.compliant == true' "$tmp/baseline.json" >/dev/null || fail "baseline JSON was not compliant"

words25="$(awk 'BEGIN { for (i = 1; i <= 25; i++) printf "r7word%02d%s", i, (i == 25 ? "" : " ") }')"
printf '# Project instructions\n\n%s\n' "$words25" >"$repo/AGENTS.md"
"$CLI" repo diff "$repo" --json >"$tmp/match.json" || fail "restatement changed the exit status"
jq -e --arg rule "$rule" '
  .compliant == true and
  any(.findings[];
    .id == "rule-restatement" and .status == "RESTATED" and .source == $rule and
    (.actual | contains("AGENTS.md:3")) and
    (.actual | contains("r7word01 r7word02")))
' "$tmp/match.json" >/dev/null || {
  printf 'expected rule: %s\n' "$rule" >&2
  cat "$tmp/match.json" >&2
  fail "25-word restatement was not reported with its source and line"
}

words24="$(awk 'BEGIN { for (i = 1; i <= 24; i++) printf "r7word%02d%s", i, (i == 24 ? "" : " ") }')"
printf '# Project instructions\n\n%s\n' "$words24" >"$repo/AGENTS.md"
"$CLI" repo diff "$repo" --json >"$tmp/short.json" || fail "24-word case changed exit status"
jq -e '.compliant and ([.findings[] | select(.id == "rule-restatement")] | length == 0)' "$tmp/short.json" >/dev/null ||
  fail "24 words were reported as a restatement"

printf '# Project instructions\n\n' >"$repo/AGENTS.md"
awk 'BEGIN { for (i = 1; i <= 30; i++) printf "r7word%02d%s", i, (i % 5 == 0 ? "\n" : "\t") }' >>"$repo/AGENTS.md"
"$CLI" repo diff "$repo" --json >"$tmp/wrapped.json" || fail "wrapped case changed exit status"
jq -e '.compliant and ([.findings[] | select(.id == "rule-restatement")] | length == 1) and any(.findings[]; .id == "rule-restatement" and (.actual | contains("AGENTS.md:3")))' "$tmp/wrapped.json" >/dev/null ||
  fail "a wrapped 30-word block was not reported once at its first line"

printf '# Project instructions\n\n%s\n@"%s"\nr7word25\n' "$words24" "$rule" >"$repo/AGENTS.md"
"$CLI" repo diff "$repo" --json >"$tmp/import.json" || fail "an import changed exit status"
jq -e '.compliant and ([.findings[] | select(.id == "rule-restatement")] | length == 0)' "$tmp/import.json" >/dev/null ||
  fail "an import was expanded or joined copied text across the reference"

printf '%s\n' '# Project instructions' >"$repo/AGENTS.md"
printf '# Claude instructions\n%s\n' "$words25" >"$repo/CLAUDE.md"
"$CLI" repo diff "$repo" --json >"$tmp/claude.json" || fail "CLAUDE restatement changed exit status"
jq -e '.compliant and any(.findings[]; .id == "rule-restatement" and (.actual | contains("CLAUDE.md:2")))' "$tmp/claude.json" >/dev/null ||
  fail "CLAUDE.md was not checked independently of its import convention"

"$CLI" repo diff "$repo" >"$tmp/text.txt" || fail "text output changed exit status"
if ! grep -Fq 'RESTATED' "$tmp/text.txt" ||
  ! grep -Fq 'CLAUDE.md:2' "$tmp/text.txt" ||
  ! grep -Fq "$rule" "$tmp/text.txt" ||
  ! grep -Fq 'r7word01 r7word02' "$tmp/text.txt"; then
  fail "text output omitted the restatement details"
fi

rm "$repo/AGENTS.md"
if "$CLI" repo diff "$repo" --json >"$tmp/missing.json"; then
  fail "a restatement hid an existing missing-instructions failure"
fi
jq -e '.compliant == false and any(.findings[]; .id == "agents-file" and .status == "MISSING") and any(.findings[]; .id == "rule-restatement")' "$tmp/missing.json" >/dev/null ||
  fail "report-only restatements changed existing failures"

printf '%s\n' "$words24" >"$repo/AGENTS.md"
printf '%s\n' 'r7word25' >"$repo/CLAUDE.md"
"$CLI" repo diff "$repo" --json >"$tmp/separate-files.json" || fail "separate files changed exit status"
jq -e '.compliant and ([.findings[] | select(.id == "rule-restatement")] | length == 0)' "$tmp/separate-files.json" >/dev/null ||
  fail "words from separate instruction files were joined"

printf '@team %s other.md\n' "$words25" >"$repo/AGENTS.md"
printf '%s\n' '# Claude instructions' >"$repo/CLAUDE.md"
"$CLI" repo diff "$repo" --json >"$tmp/mention.json" || fail "an ordinary mention changed exit status"
jq -e 'any(.findings[]; .id == "rule-restatement")' "$tmp/mention.json" >/dev/null ||
  fail "an ordinary @mention hid a copied rule"

# A match must also stay inside one canonical rule file.
mv "$rule" "$tmp/rule-backup.md"
printf '%s\n' "$words24" >"$harness/rules/fragment-one.md"
printf '%s\n' 'r7word25' >"$harness/rules/fragment-two.md"
printf '%s\n' "$words25" >"$repo/AGENTS.md"
printf '%s\n' '# Claude instructions' >"$repo/CLAUDE.md"
"$CLI" repo diff "$repo" --json >"$tmp/separate-rules.json" || fail "separate rules changed exit status"
jq -e '.compliant and ([.findings[] | select(.id == "rule-restatement")] | length == 0)' "$tmp/separate-rules.json" >/dev/null ||
  fail "words from separate canonical rules were joined"

echo "rule restatement tests: passed"
