#!/usr/bin/env bash
# Read-only report, run before a release: which diagrams cite a path that
# changed between the caption's Baseline: commit and HEAD, and the commits that
# changed it. A changed source is a prompt to re-check the diagram, not a
# defect, so the report exits 0 whatever it lists (#632).
set -euo pipefail

usage() { echo 'usage: bin/diagram-sources.sh  (run inside the repository to report on)' >&2; }
if [[ "$#" -ne 0 ]]; then
  usage
  exit 2
fi
root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo 'error: not inside a git repository' >&2
  exit 1
}
# shellcheck source=bin/lib/diagram-captions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/diagram-captions.sh"
cd "$root"

head="$(git rev-parse --short HEAD)"
pages=()
while IFS= read -r page; do pages+=("$page"); done < <(diagram_pages)
total=0 changed=0 unchecked=0
report=""
while IFS=$'\t' read -r file line caption; do
  total=$((total + 1))
  where="$file:$line"
  baseline="$(caption_baseline "$caption")"
  if [[ -z "$baseline" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: no Baseline: commit in its caption; re-check it and give it one"$'\n'
    continue
  fi
  if ! git rev-parse --quiet --verify "$baseline^{commit}" >/dev/null; then
    unchecked=$((unchecked + 1))
    report+="$where: baseline $baseline is not a commit in this repository; re-check it and move its baseline"$'\n'
    continue
  fi
  sources=()
  while IFS= read -r source; do sources+=("$source"); done < <(caption_sources "$file" "$caption" | awk '!seen[$0]++')
  [[ "${#sources[@]}" -gt 0 ]] || {
    unchecked=$((unchecked + 1))
    report+="$where: its caption names no source path; re-check it and name its sources"$'\n'
    continue
  }
  # Content, not history, decides: a change that was reverted leaves nothing to
  # re-check. The commits are listed so the re-check can start from them.
  if ! paths="$(git diff --name-only "$baseline" HEAD -- "${sources[@]}" 2>/dev/null)"; then
    unchecked=$((unchecked + 1))
    report+="$where: git cannot compare its sources (${sources[*]}); check that each is a path in this repository"$'\n'
    continue
  fi
  [[ -n "$paths" ]] || continue
  changed=$((changed + 1))
  note=""
  git merge-base --is-ancestor "$baseline" HEAD || note=" (not an ancestor of HEAD)"
  report+="$where: baseline $baseline$note"$'\n'
  report+="  changed: $(tr '\n' ' ' <<<"$paths" | sed 's/ $//')"$'\n'
  while IFS= read -r commit; do
    report+="    $commit"$'\n'
  done < <(git log --format='%h %s' "$baseline..HEAD" -- "${sources[@]}")
done < <(diagram_captions ${pages[@]+"${pages[@]}"} </dev/null)

echo "diagram sources at $head: $changed of $total diagrams cite a path changed since their baseline; $unchecked cannot be checked"
printf '%s' "$report"
if [[ "$changed" -gt 0 || "$unchecked" -gt 0 ]]; then
  echo 're-check each diagram listed against its sources, node by node; then fix it, or move its baseline to the commit checked and say it still holds'
fi
