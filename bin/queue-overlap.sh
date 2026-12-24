#!/usr/bin/env bash
# Read-only shared-file report for the current repository's open pull requests.
set -euo pipefail

if [[ "$#" -ne 0 ]]; then
  echo 'usage: agent-harness queue overlap' >&2
  exit 2
fi
for dependency in gh jq; do
  command -v "$dependency" >/dev/null 2>&1 || {
    printf 'error: queue overlap requires %s; install it and retry\n' "$dependency" >&2
    exit 1
  }
done
work="$(mktemp -d "${TMPDIR:-/tmp}/queue-overlap.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# GraphQL exposes the total file count, so the REST files limit cannot silently
# hide overlaps. gh paginates both connections within these single invocations.
query='query($owner: String!, $name: String!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    nameWithOwner
    pullRequests(states: OPEN, first: 100, after: $endCursor) {
      totalCount
      nodes {
        number baseRefName headRefName isCrossRepository changedFiles
        headRepository { nameWithOwner }
      }
      pageInfo { hasNextPage endCursor }
    }
  }
}'
if ! gh api --paginate --slurp graphql -F 'owner={owner}' -F 'name={repo}' -f "query=$query" >"$work/list.json"; then
  echo 'error: could not list open pull requests; check gh authentication and retry' >&2
  exit 1
fi
# Refuse partial pagination, GraphQL partial errors and malformed metadata before
# an empty queue can be reported. Slurp also rejects multiple top-level values.
if ! jq -se '
  def natural: type == "number" and . >= 0 and . == floor;
  def text: type == "string" and length > 0;
  length == 1 and (.[0] |
    .[0].data.repository.pullRequests.totalCount as $count |
    type == "array" and length > 0 and
    all(.[];
      (.errors == null or .errors == []) and
      (.data.repository.nameWithOwner | text) and
      (.data.repository.pullRequests |
        (.totalCount | natural) and (.nodes | type == "array" and length <= 100) and
        (.pageInfo.hasNextPage | type == "boolean") and
        all(.nodes[];
          (.number | natural and . > 0) and (.changedFiles | natural) and
          (.baseRefName | text) and (.headRefName | text) and
          (.isCrossRepository | type == "boolean") and
          (.headRepository == null or (.headRepository.nameWithOwner | text))))) and
    (.[-1].data.repository.pullRequests.pageInfo.hasNextPage == false) and
    all(.[0:-1][]; .data.repository.pullRequests.pageInfo.hasNextPage == true) and
    ([.[].data.repository.nameWithOwner] | unique | length == 1) and
    ([.[].data.repository.pullRequests.totalCount] | unique | length == 1) and
    ([.[].data.repository.pullRequests.nodes[]] |
      length == $count and (unique_by(.number) | length) == $count))
' "$work/list.json" >/dev/null 2>&1; then
  echo 'error: incomplete or invalid open PR list; retry with current gh and a stable queue' >&2
  exit 1
fi
jq -c '[.[].data.repository | .nameWithOwner as $repo | .pullRequests.nodes[] + {queueRepository:$repo}] | sort_by(.number)[]' "$work/list.json" >"$work/prs"
if [[ ! -s "$work/prs" ]]; then
  echo 'No open pull requests.'
  exit 0
fi
: >"$work/records"
while IFS= read -r pr; do
  number="$(jq -r '.number' <<<"$pr")"
  if ! gh api --paginate --slurp "repos/{owner}/{repo}/pulls/$number/files?per_page=100" >"$work/files.json"; then
    printf 'error: could not read files for PR #%s; check gh authentication and retry\n' "$number" >&2
    exit 1
  fi
  count="$(jq -r '.changedFiles' <<<"$pr")"
  if ! jq -se --argjson count "$count" '
    def text: type == "string" and length > 0;
    length == 1 and (.[0] |
      type == "array" and length > 0 and
      all(.[]; type == "array" and length <= 100 and
        all(.[];
          (.filename | text) and
          (.status | text) and
          (if has("previous_filename") then (.previous_filename | text)
           else .status != "renamed" end))) and
      ([.[][] | .filename] | length == $count and (unique | length) == $count))
  ' "$work/files.json" >/dev/null 2>&1; then
    printf 'error: incomplete or invalid files for PR #%s; retry with current gh (GitHub caps files at 3000)\n' "$number" >&2
    exit 1
  fi
  # Completeness counts the REST records above; only then expand a rename into
  # its old and new touched paths for overlap comparison.
  jq -c --argjson pr "$pr" '$pr + {files: ([.[][] | .filename, .previous_filename? | select(. != null)] | unique)}' "$work/files.json" >>"$work/records"
done <"$work/prs"

jq -sc '
  def same_repo($pr):
    $pr.isCrossRepository == false and
    $pr.headRepository.nameWithOwner == $pr.queueRepository;
  def parents($prs; $pr):
    $prs[] | select(.number != $pr.number and same_repo(.) and same_repo($pr)
      and .headRefName == $pr.baseRefName);
  def ancestors($prs; $pr; $seen):
    parents($prs; $pr) | select(.number as $n | $seen | index($n) | not) |
    ., ancestors($prs; .; $seen + [.number]);
  . as $all | map(. as $pr | . + {
    ancestors: [ancestors($all; $pr; [$pr.number]) | .number] | unique
  }) as $prs |
  range(0; length) as $i | range($i + 1; length) as $j |
  $prs[$i] as $left | $prs[$j] as $right |
  [$left.files[] | select(. as $file | $right.files | index($file))] as $files |
  select($files | length > 0) |
  {left: $left.number, right: $right.number, files: $files,
   kind: (if same_repo($left) and same_repo($right)
     and ($left.headRefName == $right.baseRefName or $right.headRefName == $left.baseRefName)
     then "stack (direct)"
     elif ($left.ancestors | index($right.number)) != null or
          ($right.ancestors | index($left.number)) != null
     then "stack (transitive)" else "overlap" end)}
' "$work/records" >"$work/pairs"
if [[ ! -s "$work/pairs" ]]; then
  echo 'No shared files among open pull requests.'
  exit 0
fi
while IFS= read -r pair; do
  jq -r '"\(.kind) #\(.left) #\(.right)"' <<<"$pair"
  # JSON strings preserve whitespace/path boundaries and escape every control
  # character, including non-ASCII terminal controls, before terminal output.
  jq -a '.files[]' <<<"$pair" | sed 's/^/  /'
done <"$work/pairs"
