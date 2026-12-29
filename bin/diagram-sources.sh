#!/usr/bin/env bash
# Read-only report, run before a release: which diagrams cite a path that
# changed between the caption's Baseline: commit and HEAD, and the commits that
# changed it. A changed source is a prompt to re-check the diagram, not a
# defect, so the report exits 0 whatever it lists (#632). It exits 1 only when
# it could not read what it reports on (#681).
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
# The report decides how a path is matched: a pathspec setting in the caller's
# environment would make git refuse --literal-pathspecs, or drop pages.
unset GIT_LITERAL_PATHSPECS GIT_GLOB_PATHSPECS GIT_NOGLOB_PATHSPECS GIT_ICASE_PATHSPECS
# shellcheck source=bin/lib/diagram-captions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/diagram-captions.sh"
cd "$root"

head="$(git rev-parse --short HEAD)"
pages=()
while IFS= read -r page; do pages+=("$page"); done < <(diagram_pages)
# Read every page before reporting on any: a summary of the pages that were
# read would say nothing about one that was not.
captions="$(diagram_captions ${pages[@]+"${pages[@]}"} </dev/null)" || {
  echo 'error: a page could not be read; the report would leave out its diagrams' >&2
  exit 1
}
total=0 changed=0 unchecked=0
report=""
while IFS=$'\t' read -r file line caption; do
  total=$((total + 1))
  where="$file:$line"
  baseline="$(caption_baseline "$caption")"
  if [[ -z "$caption" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: no caption follows it, or its fence is never closed; re-check it and caption it"$'\n'
    continue
  fi
  if [[ -z "$baseline" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: no Baseline: commit in its caption; re-check it and give it one"$'\n'
    continue
  fi
  # A prefix that names no commit, or more than one, is refused alike.
  if ! git rev-parse --quiet --verify "$baseline^{commit}" >/dev/null 2>&1; then
    unchecked=$((unchecked + 1))
    report+="$where: baseline $baseline does not name exactly one commit in this repository; re-check it and move its baseline"$'\n'
    continue
  fi
  spaced=""
  while IFS= read -r span; do
    [[ ! -e "$span" ]] || spaced="${spaced:+$spaced, }$span"
  done < <(caption_spaced_spans "$caption")
  if [[ -n "$spaced" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: its caption cites $spaced in a code span, which is not read as a source; cite it as a link with the path in angle brackets"$'\n'
    continue
  fi
  sources=()
  # Without its trailing slash, a cited path is compared as the file, directory
  # or submodule it names: git diff matches no file by "file/" (#688).
  while IFS= read -r source; do sources+=("$source"); done < <(caption_sources "$file" "$caption" | sed 's|/$||' | awk '!seen[$0]++')
  [[ "${#sources[@]}" -gt 0 ]] || {
    unchecked=$((unchecked + 1))
    report+="$where: its caption names no source path; re-check it and name its sources"$'\n'
    continue
  }
  # Content, not history, decides: a change that was reverted leaves nothing to
  # re-check. The commits are listed so the re-check can start from them.
  # A cited path is a path, not a pattern: a [ in it matches only a [.
  if ! paths="$(git --literal-pathspecs diff --name-only "$baseline" HEAD -- "${sources[@]}" 2>/dev/null)"; then
    unchecked=$((unchecked + 1))
    report+="$where: git cannot compare its sources (${sources[*]}); check that each is a path in this repository"$'\n'
    continue
  fi
  # A path in neither commit compares as unchanged, so a typo would read as a
  # diagram that still holds (#684). One removed since the baseline is a change.
  missing=""
  for source in "${sources[@]}"; do
    object="$source"
    [[ "$object" != . ]] || object=""
    # rev-parse, not cat-file: a submodule's commit is not in this repository.
    git rev-parse --quiet --verify "HEAD:$object" >/dev/null || git rev-parse --quiet --verify "$baseline:$object" >/dev/null ||
      missing="${missing:+$missing, }$source"
  done
  if [[ -n "$missing" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: its caption cites $missing, which is in neither HEAD nor baseline $baseline; correct the path, or cite one that exists"$'\n'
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
  done < <(git --literal-pathspecs log --format='%h %s' "$baseline..HEAD" -- "${sources[@]}")
done < <([[ -z "$captions" ]] || printf '%s\n' "$captions")

echo "diagram sources at $head: $changed of $total diagrams cite a path changed since their baseline; $unchecked cannot be checked"
printf '%s' "$report"
if [[ "$changed" -gt 0 || "$unchecked" -gt 0 ]]; then
  echo 're-check each diagram listed against its sources, node by node; then fix it, or move its baseline to the commit checked and say it still holds'
fi
