#!/usr/bin/env bash
# Read-only report, run before a release: which diagrams cite a path that
# changed between the caption's Baseline: commit and HEAD, and the commits that
# changed it. A changed source is a prompt to re-check the diagram, not a
# defect, so the report exits 0 whatever it lists (#632). It exits 1 only when
# it could not read what it reports on (#681). A link to a Markdown heading
# cites that section alone; a path the caption also names without an anchor is
# compared whole (#836).
set -euo pipefail

usage() { echo 'usage: bin/diagram-sources.sh  (run inside the repository to report on; a caption link to path.md#heading cites that section)' >&2; }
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

# The text of a Markdown file's section at a commit. Returns 1 when the file
# is not in that commit, 2 when no heading there matches the anchor.
section_at() { # <commit> <path> <anchor>
  local text
  text="$(git show "$1:$2" 2>/dev/null)" || return 1
  markdown_section "$3" <<<"$text" || return 2
}

# same, changed, or the commit a cited heading is missing from. A file added
# or removed between the two counts as changed, as it does when cited whole.
section_state() { # <from> <to> <path> <anchor>
  local before after rc_before=0 rc_after=0
  before="$(section_at "$1" "$3" "$4")" || rc_before=$?
  after="$(section_at "$2" "$3" "$4")" || rc_after=$?
  if [[ "$rc_after" -eq 2 ]]; then
    echo HEAD
    return
  fi
  if [[ "$rc_before" -eq 2 ]]; then
    echo "baseline $1"
    return
  fi
  if [[ "$rc_before" -ne "$rc_after" || "$before" != "$after" ]]; then echo changed; else echo same; fi
}

# The commits since the baseline that changed a path cited whole, or the text
# of a cited section; uses the caller's whole and sections arrays. A commit
# with no parent compares against an empty tree, as git log does.
changing_commits() { # <baseline>
  local commit subject ref source anchor before after touched=""
  if [[ "${#whole[@]}" -gt 0 ]]; then
    touched="$(git --literal-pathspecs log --format=%h "$1..HEAD" -- "${whole[@]}")"
  fi
  while IFS=' ' read -r commit subject; do
    if grep -qxF -- "$commit" <<<"$touched"; then
      printf '%s %s\n' "$commit" "$subject"
      continue
    fi
    for ref in ${sections[@]+"${sections[@]}"}; do
      source="${ref%%$'\t'*}" anchor="${ref#*$'\t'}"
      before="$(section_at "$commit^" "$source" "$anchor")" || before=$'\001'
      after="$(section_at "$commit" "$source" "$anchor")" || after=$'\001'
      if [[ "$before" != "$after" ]]; then
        printf '%s %s\n' "$commit" "$subject"
        break
      fi
    done
  done < <(git --literal-pathspecs log --format='%h %s' "$1..HEAD" -- "${sources[@]}")
}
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
  sources=() refs=()
  # Without its trailing slash, a cited path is compared as the file, directory
  # or submodule it names: git diff matches no file by "file/" (#688). GitHub
  # matches an anchor in any case, so #Deploy and #deploy are one section.
  while IFS= read -r ref; do refs+=("$ref"); done < <(caption_source_refs "$file" "$caption" | awk -F'\t' -v OFS='\t' '{ sub(/\/$/, "", $1) } !seen[$1 FS tolower($2)]++')
  while IFS= read -r source; do sources+=("$source"); done < <(printf '%s\n' ${refs[@]+"${refs[@]}"} | cut -f1 | awk 'NF && !seen[$0]++')
  # A path cited anywhere without an anchor is compared whole; one cited only
  # by heading anchors is compared section by section (#836).
  whole=() sections=()
  for source in ${sources[@]+"${sources[@]}"}; do
    if grep -qxF -- "$source"$'\t' <<<"$(printf '%s\n' ${refs[@]+"${refs[@]}"})"; then
      whole+=("$source")
    else
      while IFS= read -r ref; do sections+=("$ref"); done < <(printf '%s\n' ${refs[@]+"${refs[@]}"} | awk -F'\t' -v p="$source" '$1 == p')
    fi
  done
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
  # Of the changed paths, one cited whole is a change; one cited by sections
  # is a change where a cited section's text differs (#836). Every cited
  # heading is looked for, changed file or not, so a wrong anchor is not read
  # as a section that still holds.
  listed="" gone=""
  if [[ "${#whole[@]}" -gt 0 && -n "$paths" ]]; then
    listed="$(git --literal-pathspecs diff --name-only "$baseline" HEAD -- "${whole[@]}")"
  fi
  for ref in ${sections[@]+"${sections[@]}"}; do
    source="${ref%%$'\t'*}" anchor="${ref#*$'\t'}"
    state="$(section_state "$baseline" HEAD "$source" "$anchor")"
    case "$state" in
      same) ;;
      changed) listed+="${listed:+$'\n'}$source#$anchor" ;;
      *) gone="${gone:+$gone, }$source#$anchor, a heading that is not in $state" ;;
    esac
  done
  if [[ -n "$gone" ]]; then
    unchecked=$((unchecked + 1))
    report+="$where: its caption cites $gone; re-check it and cite a heading that exists, or the file"$'\n'
    continue
  fi
  [[ -n "$listed" ]] || continue
  changed=$((changed + 1))
  note=""
  git merge-base --is-ancestor "$baseline" HEAD || note=" (not an ancestor of HEAD)"
  report+="$where: baseline $baseline$note"$'\n'
  report+="  changed: $(tr '\n' ' ' <<<"$listed" | sed 's/ $//')"$'\n'
  while IFS= read -r commit; do
    report+="    $commit"$'\n'
  done < <(changing_commits "$baseline")
done < <([[ -z "$captions" ]] || printf '%s\n' "$captions")

echo "diagram sources at $head: $changed of $total diagrams cite a path changed since their baseline; $unchecked cannot be checked"
printf '%s' "$report"
if [[ "$changed" -gt 0 || "$unchecked" -gt 0 ]]; then
  echo 're-check each diagram listed against its sources, node by node; then fix it, or move its baseline to the commit checked and say it still holds'
fi
