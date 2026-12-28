# shellcheck shell=bash
# Reads diagram captions: the knowledge test checks them, and
# bin/diagram-sources.sh reports which diagrams' sources changed. One reader,
# so the two cannot disagree on what a diagram cites.
#
# A diagram in the README, CONTRIBUTING or docs/ is a Mermaid block (a fence of
# backticks or tildes opened with "mermaid") or an SVG image, written as an
# image link to a .svg file. It is followed by an italic caption: a
# "Baseline:" commit, then the diagram's sources as repository paths, written
# as links relative to the page or as code spans relative to the root.

# The pages that may hold a diagram, relative to the repository root. Run it
# from the root.
diagram_pages() {
  local page
  for page in README.md CONTRIBUTING.md; do
    [[ ! -f "$page" ]] || printf '%s\n' "$page"
  done
  [[ ! -d docs ]] || find docs -name '*.md' | LC_ALL=C sort
}

# One line per diagram in the given pages: page, line, caption, tab-separated.
# The caption is empty when the diagram has none.
# shellcheck disable=SC2016 # the backticks below are Markdown, not commands
diagram_captions() {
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

# The caption's Baseline: commit, or nothing.
caption_baseline() {
  # shellcheck disable=SC2016
  local pattern='Baseline: `([0-9a-f]{7,40})`'
  [[ "$1" =~ $pattern ]] && printf '%s\n' "${BASH_REMATCH[1]}"
  return 0
}

# Folds "." and ".." out of a relative path, without touching the filesystem,
# so a source that no longer exists still has a name.
normalize_path() {
  local part parts=() kept=() trail="" joined=""
  [[ "$1" != */ ]] || trail=/
  IFS=/ read -ra parts <<<"$1"
  for part in ${parts[@]+"${parts[@]}"}; do
    case "$part" in
      '' | .) ;;
      ..) if [[ "${#kept[@]}" -gt 0 && "${kept[${#kept[@]} - 1]}" != .. ]]; then unset 'kept[${#kept[@]}-1]'; else kept+=(..); fi ;;
      *) kept+=("$part") ;;
    esac
  done
  for part in ${kept[@]+"${kept[@]}"}; do joined="${joined:+$joined/}$part"; done
  printf '%s%s\n' "${joined:-.}" "$trail"
}

# The caption's sources, one per line, as paths from the repository root:
# links resolve from the page, code spans from the root. A URL, an anchor, a
# branch, a glob or a home path is not a source.
# shellcheck disable=SC2016 # the backticks below are Markdown, not commands
caption_sources() {
  local page="$1" caption="$2" target span
  while IFS= read -r target; do
    target="${target%%#*}"
    case "$target" in '' | *://* | mailto:*) continue ;; esac
    normalize_path "$(dirname "$page")/$target"
  done < <(grep -oE '\]\([^)]+\)' <<<"$caption" | sed -e 's/^](//' -e 's/)$//' || true)
  while IFS= read -r span; do
    case "$span" in *[[:space:]]* | *'*'* | '~'* | *://* | origin/*) continue ;; */* | *.[A-Za-z]*) ;; *) continue ;; esac
    normalize_path "$span"
  done < <(grep -oE '`[^`]+`' <<<"$caption" | tr -d '`' || true)
}
