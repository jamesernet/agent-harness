#!/usr/bin/env bash
# Exercise the command seam with paginated GitHub responses, never live GitHub.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$SCRIPT_DIR/../bin/agent-harness"
work="$(mktemp -d "${TMPDIR:-/tmp}/queue-overlap-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/home" "$work/files"
# The helper and fake gh use the same Bash version as this test's caller.
ln -s "$BASH" "$work/bin/bash"
export HOME="$work/home" QUEUE_FIXTURE="$work"
export PATH="$work/bin:$PATH" NO_COLOR=1
cat >"$work/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2 $3" == 'api --paginate --slurp' ]] || exit 80
case "$4" in
  graphql)
    echo list >>"$QUEUE_FIXTURE/calls"
    [[ ! -f "$QUEUE_FIXTURE/fail-list" ]] || { echo 'fake gh list failure' >&2; exit 1; }
    cat "$QUEUE_FIXTURE/list.json"
    ;;
  repos/*/pulls/*/files*)
    number="${4#*/pulls/}"
    number="${number%%/*}"
    echo "files $number" >>"$QUEUE_FIXTURE/calls"
    [[ ! -f "$QUEUE_FIXTURE/fail-$number" ]] || { echo 'fake gh files failure' >&2; exit 1; }
    cat "$QUEUE_FIXTURE/files/$number.json"
    ;;
  *) exit 81 ;;
esac
GH
chmod +x "$work/bin/gh"
fail() {
  printf 'queue overlap: %s\n' "$*" >&2
  exit 1
}
queue() {
  jq -n --argjson nodes "$1" --arg repo "${2:-acme/widgets}" '[{data:{repository:{nameWithOwner:$repo,pullRequests:{nodes:$nodes,totalCount:($nodes|length),pageInfo:{hasNextPage:false,endCursor:null}}}}}]' >"$work/list.json"
  : >"$work/calls"
}
pr() {
  jq -cn --argjson number "$1" --arg base "$2" --arg head "$3" --argjson count "$4" '{number:$number,baseRefName:$base,headRefName:$head,isCrossRepository:false,headRepository:{nameWithOwner:"acme/widgets"},changedFiles:$count}'
}
files() { jq -n --argjson names "$2" '[$names|map({filename:.,status:"modified"})]' >"$work/files/$1.json"; }
run() {
  rc=0
  bash "$CHECK" queue overlap >"$work/out" 2>"$work/err" || rc=$?
}
expect_output() {
  [[ "$rc" -eq 0 ]] || fail "unexpected exit $rc: $(cat "$work/err")"
  [[ "$(cat "$work/out")" == "$1" ]] || fail "unexpected output: $(cat "$work/out")"
}

# Three PRs: the declared stack is separate from two independent overlaps.
queue "[$(pr 3 main third 2),$(pr 2 first second 2),$(pr 1 main first 1)]"
files 1 '["common file.md"]'
files 2 '["other.md","common file.md"]'
files 3 '["common file.md","other.md"]'
run
expect_output 'stack (direct) #1 #2
  "common file.md"
overlap #1 #3
  "common file.md"
overlap #2 #3
  "common file.md"
  "other.md"'
[[ "$(cat "$work/calls")" == $'list\nfiles 1\nfiles 2\nfiles 3' ]] || fail 'expected one listing and one files call per PR'

# Empty and disjoint queues have explicit, successful results.
queue '[]'
run
expect_output 'No open pull requests.'
[[ "$(cat "$work/calls")" == list ]] || fail 'an empty queue fetched files'
queue "[$(pr 1 main first 1),$(pr 2 main second 1)]"
files 1 '["first.md"]'
files 2 '["second.md"]'
run
expect_output 'No shared files among open pull requests.'

queue "[$(pr 1 main first 1)]"
files 1 '["first.md"]'
run
expect_output 'No shared files among open pull requests.'

# Declared same-repository ancestry is transitive; a fork's matching branch
# name is not a declaration that its PR belongs to this stack.
queue "[$(pr 3 second third 1),$(pr 1 main first 1),$(pr 2 first second 1)]"
for number in 1 2 3; do files "$number" '["common.md"]'; done
run
expect_output 'stack (direct) #1 #2
  "common.md"
stack (transitive) #1 #3
  "common.md"
stack (direct) #2 #3
  "common.md"'
queue "[$(pr 1 main first 1),$(pr 2 first second 1 | jq '.isCrossRepository = true | .headRepository.nameWithOwner = "other/widgets"')]"
run
expect_output 'overlap #1 #2
  "common.md"'
queue "[$(pr 1 main first 1 | jq '.isCrossRepository = true | .headRepository.nameWithOwner = "other/widgets"'),$(pr 2 first second 1)]"
run
expect_output 'overlap #1 #2
  "common.md"'

# Both connections span pages. A collision on the last file page must survive.
queue "[$(pr 1 main first 101),$(pr 2 main second 1)]"
jq '.[0] as $page | [$page | .data.repository.pullRequests.nodes as $nodes |
  .data.repository.pullRequests.nodes = [$nodes[0]] |
  .data.repository.pullRequests.pageInfo = {hasNextPage:true,endCursor:"cursor"}] +
  [$page | .data.repository.pullRequests.nodes = [.data.repository.pullRequests.nodes[1]]]' "$work/list.json" >"$work/pages"
mv "$work/pages" "$work/list.json"
jq -n '[[range(0;100) | {filename:("file-" + tostring),status:"modified"}],[{filename:"last.md",status:"modified"}]]' >"$work/files/1.json"
files 2 '["last.md"]'
run
expect_output 'overlap #1 #2
  "last.md"'
[[ "$(wc -l <"$work/calls" | tr -d ' ')" == 3 ]] || fail 'pagination exceeded the gh invocation bound'
# Missing listing pages are not an empty or disjoint queue.
jq '[.[0]]' "$work/list.json" >"$work/pages"
mv "$work/pages" "$work/list.json"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'incomplete listing reported success'
[[ "$(cat "$work/err")" == *'incomplete or invalid open PR list'* ]] || fail 'listing diagnostic was not useful'

# A successful files response can still be truncated (including GitHub's
# 3,000-file cap); compare its distinct paths with the PR's changedFiles count.
queue "[$(pr 1 main first 101)]"
jq -n '[[range(0;100) | {filename:("file-" + tostring),status:"modified"}]]' >"$work/files/1.json"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'incomplete files reported success'
[[ "$(cat "$work/err")" == *'incomplete or invalid files for PR #1'* ]] || fail 'files diagnostic did not name the PR'
queue "[$(pr 1 main first 3001)]"
jq -n '[range(0;30) as $page | [range($page*100; ($page+1)*100) | {filename:("file-" + tostring),status:"modified"}]]' >"$work/files/1.json"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'the REST file cap hid missing files'
queue "[$(pr 1 main first 2)]"
printf '%s\n' '[[{"filename":"same.md","status":"modified"},{"filename":"same.md","status":"modified"}]]' >"$work/files/1.json"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'duplicate paths satisfied completeness'

# Malformed/partial-success payloads and gh failures are never empty success.
for payload in 'null' '{}' '[]' '[{"errors":[{"message":"partial"}]}]' 'not json'; do
  printf '%s\n' "$payload" >"$work/list.json"
  run
  [[ "$rc" -ne 0 && ! -s "$work/out" && -s "$work/err" ]] || fail "invalid listing accepted: $payload"
done
queue "[$(pr 1 main first 1)]"
for mutation in '.totalCount = 0' 'del(.totalCount)' '.nodes += .nodes' '.nodes[0].number = "1"' '.nodes[0].isCrossRepository = "false"' '.nodes[0].changedFiles = -1' '.pageInfo.hasNextPage = true'; do
  jq ".[0].data.repository.pullRequests |= ($mutation)" "$work/list.json" >"$work/changed"
  cp "$work/list.json" "$work/saved"
  mv "$work/changed" "$work/list.json"
  run
  [[ "$rc" -ne 0 && ! -s "$work/out" && -s "$work/err" ]] || fail "invalid metadata accepted: $mutation"
  mv "$work/saved" "$work/list.json"
done
jq '.[0].errors = [{message:"partial"}]' "$work/list.json" >"$work/changed"
cp "$work/list.json" "$work/saved"
mv "$work/changed" "$work/list.json"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'partial GraphQL success was accepted'
mv "$work/saved" "$work/list.json"
for payload in 'null' '[]' '[null]' '[[{}]]' '[[]]' 'not json'; do
  printf '%s\n' "$payload" >"$work/files/1.json"
  run
  [[ "$rc" -ne 0 && ! -s "$work/out" && -s "$work/err" ]] || fail "invalid files accepted: $payload"
done
queue '[]'
touch "$work/fail-list"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'failed listing reported success'
[[ "$(cat "$work/err")" == *'could not list open pull requests'* ]] || fail 'missing listing failure diagnostic'
rm "$work/fail-list"
queue "[$(pr 1 main first 1),$(pr 2 main second 1)]"
files 1 '["same.md"]'
touch "$work/fail-2"
run
[[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail 'late gh failure leaked a partial report'
[[ "$(cat "$work/err")" == *'could not read files for PR #2'* ]] || fail 'missing PR failure diagnostic'
rm "$work/fail-2"

# Output escapes paths as quoted JSON strings, with no terminal controls;
# distinct whitespace, quotes, backslashes and Unicode remain distinguishable.
queue "[$(pr 2 main second 8),$(pr 1 main first 8)]"
names='["docs/a file.md","line\nbreak","tab\tname","\u001b[31mred","\u007fdelete","\u009b31m","quote\"slash\\end","é.md"]'
files 1 "$names"
files 2 "$names"
run
expect_output 'overlap #1 #2
  "\u001b[31mred"
  "docs/a file.md"
  "line\nbreak"
  "quote\"slash\\end"
  "tab\tname"
  "\u007fdelete"
  "\u009b31m"
  "\u00e9.md"'
cp "$work/out" "$work/ordered"
jq '[.[0] | .data.repository.pullRequests.nodes |= reverse]' "$work/list.json" >"$work/changed"
mv "$work/changed" "$work/list.json"
jq 'map(reverse)' "$work/files/1.json" >"$work/changed"
mv "$work/changed" "$work/files/1.json"
run
[[ "$rc" -eq 0 ]] && cmp -s "$work/ordered" "$work/out" || fail 'response order changed the report'

# A deleted source repository cannot be certified as a same-repository stack.
queue "[$(pr 1 main first 1 | jq '.headRepository = null'),$(pr 2 first second 1)]"
files 1 '["same.md"]'
files 2 '["same.md"]'
run
expect_output 'overlap #1 #2
  "same.md"'
queue "[$(pr 1 main first 0)]"
files 1 '[]'
run
expect_output 'No shared files among open pull requests.'

# REST rename records count as one changed file but touch both paths.
rename_fixture="$SCRIPT_DIR/fixtures/queue-overlap/rename-files.json"
queue "[$(pr 1 main first 1),$(pr 2 main second 1)]"
jq '."rename-a"' "$rename_fixture" >"$work/files/1.json"
for other in modify-old rename-b modify-new rename-c; do
  jq --arg other "$other" '.[$other]' "$rename_fixture" >"$work/files/2.json"
  run
  case "$other" in
    modify-old | rename-b) name='old name.md' ;;
    *) name='new name.md' ;;
  esac
  expect_output "overlap #1 #2
  \"$name\""
done
# Malformed rename metadata must fail instead of silently losing the old path.
for mutation in 'del(.previous_filename)' '.previous_filename = null' '.previous_filename = ""' '.previous_filename = 7' '.previous_filename = []' '.previous_filename = {}' 'del(.status)' '.status = null' '.status = 7'; do
  jq ".[\"rename-a\"] | .[0][0] |= ($mutation)" "$rename_fixture" >"$work/files/1.json"
  run
  [[ "$rc" -ne 0 && ! -s "$work/out" ]] || fail "malformed rename accepted: $mutation"
  [[ "$(cat "$work/err")" == *'incomplete or invalid files for PR #1'* ]] || fail 'rename diagnostic did not name the PR'
done

# Replay actual immutable file lists of the published #510 stack, plus the
# concurrent PRs named in #530. Provenance and scope live with the fixture.
fixture="$SCRIPT_DIR/fixtures/queue-overlap/510-published-stack.json"
queue "$(jq -c '[.prs[] | {number,baseRefName,headRefName,isCrossRepository:false,
  headRepository:{nameWithOwner:"jamesernet/agent-harness"},changedFiles:(.files|length)}]' "$fixture")" jamesernet/agent-harness
while IFS= read -r entry; do
  files "$(jq -r '.number' <<<"$entry")" "$(jq -c '.files' <<<"$entry")"
done < <(jq -c '.prs[]' "$fixture")
run
[[ "$rc" -eq 0 ]] || fail "historical replay failed: $(cat "$work/err")"
pair_files() {
  awk -v heading="$1" '$0 == heading {found=1; next} found && /^  / {print; next} found {exit}' "$work/out"
}
[[ "$(pair_files 'overlap #521 #527')" == '  "bin/agent-harness"
  "docs/operations.md"
  "rules/handoff-and-briefs.md"' ]] || fail '#527/#521 historical overlap missing'
[[ "$(pair_files 'overlap #521 #528')" == '  "docs/operations.md"' ]] || fail '#528/#521 historical overlap missing'
[[ "$(pair_files 'overlap #522 #528')" == '  "tests/bootstrap-test.sh"' ]] || fail '#528/#522 historical overlap missing'
[[ -n "$(pair_files 'stack (direct) #527 #528')" ]] || fail 'historical stack not marked'
[[ "$(wc -l <"$work/calls" | tr -d ' ')" == 9 ]] || fail 'historical replay exceeded gh call bound'

rc=0
bash "$CHECK" queue overlap unexpected >"$work/out" 2>"$work/err" || rc=$?
[[ "$rc" -eq 2 && ! -s "$work/out" ]] || fail 'unknown arguments were accepted'

echo 'queue overlap: passed'
