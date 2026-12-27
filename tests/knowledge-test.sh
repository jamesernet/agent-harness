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
# A diagram in the README, CONTRIBUTING or docs/ is a Mermaid block (a fence of
# backticks or tildes opened with "mermaid") or an SVG image written as
# ![alt](file.svg). It is followed by an italic caption: a "Baseline:" commit,
# then the diagram's sources as repository paths, written as links relative to
# the page or as code spans relative to the repository root. A source that is
# renamed or removed leaves the diagram pointing at nothing, so it fails here as
# a concept source does above. Whether the diagram still matches its sources is
# a re-check against the code, which no test makes (#569).
# shellcheck disable=SC2016 # the backticks below are Markdown, not commands
captions() {
  awk '
    function flush() { if (want) print path "\t" at "\t" cap; want = 0; cap = "" }
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    BEGIN { opener = "^[[:space:]]*(```|~~~)"; image = "!\\[.*\\]\\([^)]*\\.svg[^)]*\\)" }
    FNR == 1 { flush(); fence = ""; path = FILENAME }
    fence != "" {
      # A fence closes only on a line of its own character, at least as long.
      t = trim($0)
      run = (substr(fence, 1, 1) == "`") ? (t ~ /^`+$/) : (t ~ /^~+$/)
      if (run && length(t) >= length(fence)) { fence = ""; if (mermaid) { want = 1; cap = "" } }
      next
    }
    want && cap == "" && $0 ~ /^[[:space:]]*$/ { next }
    want && cap == "" && $0 ~ /^[[:space:]]*\*[^*[:space:]]/ { cap = trim($0); next }
    want && cap != "" && $0 !~ /^[[:space:]]*$/ && $0 !~ opener && $0 !~ image { cap = cap " " $0; next }
    want { flush() }
    $0 ~ opener {
      t = trim($0); match(t, /^(`+|~+)/)
      fence = substr(t, 1, RLENGTH); mermaid = (trim(substr(t, RLENGTH + 1)) ~ /^mermaid/); at = FNR
      next
    }
    $0 ~ image { want = 1; at = FNR; cap = "" }
    END { flush() }
  ' "$@"
}

pages=(README.md CONTRIBUTING.md)
while IFS= read -r page; do pages+=("$page"); done < <(cd "$SRC" && find docs -name '*.md' | LC_ALL=C sort)
# shellcheck disable=SC2016
baseline='Baseline: `[0-9a-f]{7,40}`'
diagrams=0
# shellcheck disable=SC2016
while IFS=$'\t' read -r file line caption; do
  where="$file:$line"
  [[ -n "$caption" ]] || fail "$where: the diagram has no caption; follow it with an italic caption giving a Baseline: commit and its sources as repository paths"
  [[ "$caption" =~ $baseline ]] || fail "$where: the caption has no Baseline: label with a commit"
  sources=0
  while IFS= read -r target; do
    target="${target%%#*}"
    case "$target" in '' | *://* | mailto:*) continue ;; esac
    [[ -e "$SRC/$(dirname "$file")/$target" ]] || fail "$where: the caption cites $target, which is not in the tree; update the caption"
    sources=$((sources + 1))
  done < <(grep -oE '\]\([^)]+\)' <<<"$caption" | sed -e 's/^](//' -e 's/)$//' || true)
  while IFS= read -r span; do
    # A branch, a glob, a home path or a URL in a code span is not a source path.
    case "$span" in *[[:space:]]* | *'*'* | '~'* | *://* | origin/*) continue ;; */* | *.[A-Za-z]*) ;; *) continue ;; esac
    [[ -e "$SRC/$span" ]] || fail "$where: the caption cites $span, which is not in the tree; update the caption"
    sources=$((sources + 1))
  done < <(grep -oE '`[^`]+`' <<<"$caption" | tr -d '`' || true)
  [[ "$sources" -gt 0 ]] || fail "$where: the caption names no repository path as a source"
  diagrams=$((diagrams + 1))
done < <(cd "$SRC" && captions "${pages[@]}")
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
