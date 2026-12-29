#!/usr/bin/env bash
set -euo pipefail

# docs/knowledge/ describes this repository and cites its files. Two things can
# rot it without anyone editing it: a concept that stops being valid OKF, and a
# cited file that is renamed or removed. The second needs no dependencies, so it
# always runs; the first uses the validation kit that ships with the
# repo-knowledge skill, in place, and skips where its pinned parser is not
# available. What neither can check is whether a concept is still TRUE.

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIBRARY="$SRC/docs/knowledge"
KIT="$SRC/skills/repo-knowledge/assets/validation"

fail() {
  echo "knowledge test failed: $*" >&2
  exit 1
}

[[ -f "$LIBRARY/index.md" ]] || fail "missing $LIBRARY/index.md"

# --- every cited repository path still exists ---------------------------------
# A source is an immutable URL at one commit, so the URL keeps resolving after
# the file moves and nothing else would say the concept now points at history.
cited=0
while IFS= read -r line; do
  file="${line%%:*}"
  # Cut at the URL, never at the first "/agent-harness/": the checkout that
  # holds this file is usually a directory of that name.
  url="${line#*resource: }"
  path="${url#https://github.com/*/agent-harness/}"
  case "$path" in
    blob/* | tree/*) ;;
    *) continue ;; # an issue or an outside source, not a path in this tree
  esac
  path="${path#*/}" # drop blob|tree
  path="${path#*/}" # drop the commit
  [[ -e "$SRC/$path" ]] || fail "$file cites $path, which is not in the tree; update the concept and its source"
  cited=$((cited + 1))
done < <(grep -r -E '^[[:space:]]+resource: https://github\.com/[^/]+/agent-harness/' "$LIBRARY" --include='*.md' || true)
[[ "$cited" -gt 0 ]] || fail "no cited repository paths were found; the source format has changed"

# --- every diagram caption cites repository paths that exist ------------------
# bin/lib/diagram-captions.sh says what a diagram and its caption are. A source
# that is renamed or removed leaves the diagram pointing at nothing, so it fails
# here as a concept source does above. Whether the diagram still matches its
# sources is a re-check against the code, which no test makes (#569);
# bin/diagram-sources.sh lists the diagrams whose sources changed since their
# baseline, for that re-check at release.
# shellcheck source=bin/lib/diagram-captions.sh
source "$SRC/bin/lib/diagram-captions.sh"
pages=()
while IFS= read -r page; do pages+=("$page"); done < <(cd "$SRC" && diagram_pages)
captions="$(cd "$SRC" && diagram_captions "${pages[@]}" </dev/null)" || fail "a page could not be read, so its diagrams were not checked"
diagrams=0
while IFS=$'\t' read -r file line caption; do
  where="$file:$line"
  [[ -n "$caption" ]] || fail "$where: the diagram has no caption, or its fence is never closed; follow it with an italic caption giving a Baseline: commit and its sources as repository paths"
  [[ -n "$(caption_baseline "$caption")" ]] || fail "$where: the caption has no Baseline: label with a commit"
  sources=0
  while IFS= read -r source; do
    [[ -e "$SRC/$source" ]] || fail "$where: the caption cites $source, which is not in the tree; update the caption"
    sources=$((sources + 1))
  done < <(caption_sources "$file" "$caption")
  while IFS= read -r span; do
    [[ ! -e "$SRC/$span" ]] || fail "$where: the caption cites $span in a code span, which is not read as a source; cite it as a link with the path in angle brackets"
  done < <(caption_spaced_spans "$caption")
  [[ "$sources" -gt 0 ]] || fail "$where: the caption names no repository path as a source"
  diagrams=$((diagrams + 1))
done < <([[ -z "$captions" ]] || printf '%s\n' "$captions")
[[ "$diagrams" -gt 0 ]] || fail "no diagrams were found; the diagram format has changed"

# --- the library is valid under the repo-knowledge profile -------------------
if python3 -c 'from importlib.metadata import version; assert version("PyYAML") == "6.0.3"; assert version("markdown-it-py") == "3.0.0"; assert version("mdurl") == "0.1.2"; assert version("mdit-py-plugins") == "0.4.2"' >/dev/null 2>&1; then
  PYTHON=(python3)
elif command -v uv >/dev/null 2>&1; then
  PYTHON=(uv run --no-project --with-requirements "$KIT/requirements.txt" python3)
else
  echo "knowledge tests: $cited cited paths exist and $diagrams diagram captions cite existing paths; OKF validation skipped (need uv or Python with pinned validation dependencies)"
  exit 0
fi

out="$("${PYTHON[@]}" "$KIT/check.py" "$LIBRARY" 2>&1)" || fail "docs/knowledge does not pass the repo-knowledge profile:
$out"

echo "knowledge tests: passed; $diagrams diagram captions cite existing paths"
