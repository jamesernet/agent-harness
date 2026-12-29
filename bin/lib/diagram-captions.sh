# shellcheck shell=bash
# Reads diagram captions: the knowledge test checks them, and
# bin/diagram-sources.sh reports which diagrams' sources changed. One reader,
# so the two cannot disagree on what a diagram cites.
#
# A diagram in the README, CONTRIBUTING or docs/ is a Mermaid block (a fence of
# backticks or tildes opened with "mermaid", in a block quote or not) or an SVG
# image: an inline image link to a .svg file, a reference-style one (full,
# collapsed or shortcut) whose definition on the page names a .svg file, or an
# HTML img whose src does. It is followed by an italic caption: a "Baseline:"
# commit, then the diagram's sources as repository paths, written as links
# relative to the page or as code spans relative to the root.

# The tracked pages that may hold a diagram, relative to the repository root.
# Run it from the root. An untracked page is not part of any commit. The files
# are filtered here, not by a git pathspec, which the caller's environment can
# make literal or stop from matching across directories.
diagram_pages() {
  local page
  while IFS= read -r -d '' page; do
    case "$page" in README.md | CONTRIBUTING.md | docs/*.md) printf '%s\n' "$page" ;; esac
  done < <(git ls-files -z)
}

# One line per diagram in the given pages: page, line, caption, tab-separated.
# The caption is empty when the diagram has none, or when its fence is never
# closed, so the caption is inside it. Fails when a page cannot be read.
# shellcheck disable=SC2016 # the backticks below are Markdown, not commands
diagram_captions() {
  local page
  # Some awks read a directory as an empty page; none of them is a page. A tab
  # or a newline in a name would split the rows below, and the page's links
  # would resolve from the wrong directory.
  for page in "$@"; do
    [[ -f "$page" && -r "$page" && "$page" != *$'\t'* && "$page" != *$'\n'* ]] || {
      printf 'cannot read %q as a page\n' "$page" >&2
      return 1
    }
  done
  awk '
    function flush() { if (want) { n++; rp[n] = path; rl[n] = at; rc[n] = cap; rr[n] = ref } want = 0; cap = ""; ref = "" }
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    # A page is printed once it is read, since a reference-style image is a
    # diagram only if its definition, anywhere on the page, names an SVG.
    function page_end(i) {
      if (fence != "" && mermaid) { want = 1; cap = "" }
      flush()
      for (i = 1; i <= n; i++) if (rr[i] == "" || tolower(defs[rr[i]]) ~ /\.svg([?#]|$)/) print rp[i] "\t" rl[i] "\t" rc[i]
      n = 0; split("", defs); fence = ""
    }
    BEGIN {
      opener = "^[[:space:]]*(```|~~~)"; image = "!\\[.*\\]\\([^)]*\\.svg[^)]*\\)"
      html = "<img[^>]*src=[\"\047]?[^\"\047 >]*\\.svg"; refimg = "!\\[[^]]*\\]\\[[^]]*\\]"
      # A shortcut ![x] is one only where no ( or [ follows its label. It does
      # not end a caption: prose and code spans hold one far more often than a
      # diagram follows its caption with no blank line, and Markdown renders
      # an image there inside the paragraph of the caption.
      shortcut = "!\\[[^]]+\\]([^[(]|$)"
      def = "^[[:space:]]*\\[[^]]+\\]:"
    }
    FNR == 1 { if (path != "") page_end(); path = FILENAME }
    {
      # A block quote is read as its content; inside a fence, only if the
      # fence opened in one. The quote, and a fence opened in it, end at the
      # first line outside it.
      s = $0; quoted = sub(/^[[:space:]]*(>[[:space:]]?)+/, "", s)
      if (fence != "" && fenceq && !quoted) { fence = ""; if (mermaid) { want = 1; cap = "" } }
      if (fence == "" || fenceq) $0 = s
      # HTML tags and file names match in any case.
      lc = tolower($0)
    }
    fence != "" {
      # A fence closes only on a line of its own character, at least as long.
      t = trim($0)
      run = (substr(fence, 1, 1) == "`") ? (t ~ /^`+$/) : (t ~ /^~+$/)
      if (run && length(t) >= length(fence)) { fence = ""; if (mermaid) { want = 1; cap = "" } }
      next
    }
    want && cap == "" && $0 ~ /^[[:space:]]*$/ { next }
    want && cap == "" && $0 ~ /^[[:space:]]*\*[^*[:space:]]/ { cap = trim($0); next }
    want && cap != "" && $0 !~ /^[[:space:]]*$/ && $0 !~ opener && lc !~ image && lc !~ html && lc !~ refimg { cap = cap " " $0; next }
    want { flush() }
    $0 ~ opener {
      t = trim($0); match(t, /^(`+|~+)/)
      fence = substr(t, 1, RLENGTH); mermaid = (trim(substr(t, RLENGTH + 1)) ~ /^mermaid/); at = FNR; fenceq = quoted
      next
    }
    $0 ~ def {
      t = trim($0); k = index(t, "]:"); label = tolower(substr(t, 2, k - 2))
      url = trim(substr(t, k + 2))
      # A destination in angle brackets may hold a space; otherwise it ends at one.
      if (url ~ /^</) { sub(/^</, "", url); sub(/>.*$/, "", url) } else sub(/[[:space:]].*$/, "", url)
      defs[label] = url
      next
    }
    lc ~ image || lc ~ html { want = 1; at = FNR; cap = ""; ref = ""; next }
    lc ~ refimg {
      match($0, refimg); m = substr($0, RSTART, RLENGTH); k = index(m, "][")
      label = substr(m, k + 2, length(m) - k - 2); if (label == "") label = substr(m, 3, k - 3)
      want = 1; at = FNR; cap = ""; ref = tolower(label); next
    }
    lc ~ shortcut {
      match($0, shortcut); m = substr($0, RSTART, RLENGTH); k = index(m, "]")
      want = 1; at = FNR; cap = ""; ref = tolower(substr(m, 3, k - 3))
    }
    END { if (path != "") page_end() }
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
    target="${target#<}" target="${target%>}" # a destination with a space is <bracketed>
    target="${target%%#*}"
    case "$target" in '' | *://* | mailto:*) continue ;; esac
    normalize_path "$(dirname "$page")/$target"
  done < <(grep -oE '\]\([^)]+\)' <<<"$caption" | sed -e 's/^](//' -e 's/)$//' || true)
  while IFS= read -r span; do
    case "$span" in *[[:space:]]* | *'*'* | '~'* | *://* | origin/*) continue ;; */* | *.[A-Za-z]*) ;; *) continue ;; esac
    normalize_path "$span"
  done < <(grep -oE '`[^`]+`' <<<"$caption" | tr -d '`' || true)
}

# The caption's code spans that hold a space. caption_sources skips them, since
# a span with a space is usually a command; one that names a path is a source
# nobody reads, so callers refuse it.
# shellcheck disable=SC2016
caption_spaced_spans() {
  local span
  while IFS= read -r span; do
    case "$span" in *[[:space:]]*) printf '%s\n' "$span" ;; esac
  done < <(grep -oE '`[^`]+`' <<<"$1" | tr -d '`' || true)
}
