# shellcheck shell=bash
# Reads diagram captions: the knowledge test checks them, and
# bin/diagram-sources.sh reports which diagrams' sources changed. One reader,
# so the two cannot disagree on what a diagram cites.
#
# A diagram in the README, CONTRIBUTING or docs/ is a Mermaid block (a fence of
# backticks or tildes opened with "mermaid", in a block quote or not) or an SVG
# image: an inline image link to a .svg file, a reference image (full,
# collapsed or shortcut) with a definition on the page that names a .svg file,
# or an HTML img whose src does. It is followed by an italic caption: a
# "Baseline:" commit, then the diagram's sources as repository paths, written
# as links relative to the page or as code spans relative to the root.
#
# A limit: the inline image pattern runs from the first "![" on a line to a
# later "](file.svg)" on it, whatever sits between, because alt text may hold
# brackets. So a line holding "![" and, later, an inline link to a .svg file
# reads exactly as a line holding an SVG image does. Most often that gives a
# diagram with no caption, in prose or cutting a caption short, which stops
# the knowledge test and is listed by the report. To avoid it, put the link
# before the "![", or on another line (#697).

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
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    function flush() { if (want) print path "\t" at "\t" cap; want = 0; cap = "" }
    # Reads one line past the fences. A block quote is read as its content;
    # inside a fence, only if the fence opened in one. The quote, and a fence
    # opened in it, end at the first line outside it. Leaves the line as read
    # in cur, and in lc in lower case, since HTML tags and file names match in
    # any case. Sets ended when a Mermaid fence ends here, and returns 1 when
    # the line is inside a fence or closes it.
    function step(raw,   s, t, run) {
      ended = 0
      s = raw; quoted = sub(/^[[:space:]]*(>[[:space:]]?)+/, "", s)
      if (fence != "" && fenceq && !quoted) { fence = ""; ended = mermaid }
      cur = (fence == "" || fenceq) ? s : raw
      lc = tolower(cur)
      if (fence == "") return 0
      # A fence closes only on a line of its own character, at least as long.
      t = trim(cur)
      run = (substr(fence, 1, 1) == "`") ? (t ~ /^`+$/) : (t ~ /^~+$/)
      if (run && length(t) >= length(fence)) { fence = ""; ended = mermaid }
      return 1
    }
    function open_fence(i,   t) {
      t = trim(cur); match(t, /^(`+|~+)/)
      fence = substr(t, 1, RLENGTH); mermaid = (trim(substr(t, RLENGTH + 1)) ~ /^mermaid/); opened = i; fenceq = quoted
    }
    # Whether the line holds a reference image that is a diagram: full
    # ![a][label], collapsed ![label][] or shortcut ![label], where a
    # definition of the label names an SVG. An inline image ![a](file) is not
    # one. Any on the line counts, as an inline SVG image does, so an ![x] in
    # the prose before a diagram does not hide it.
    function svg_ref(s,   label) {
      while (match(s, bang)) {
        label = substr(s, RSTART + 2, RLENGTH - 3); s = substr(s, RSTART + RLENGTH)
        if (s ~ /^\(/) continue
        if (match(s, second) && RLENGTH > 2) label = substr(s, 2, RLENGTH - 2)
        if (tolower(defs[tolower(label)]) ~ /\.svg([?#]|$)/) return 1
      }
      return 0
    }
    # A page is read once it is whole: first for its reference definitions,
    # which may follow the images that use them, then for its diagrams. An
    # image is judged with every definition known, so one that is not a
    # diagram takes no caption and hides no line.
    function page_end(i, t, k, label, url, inside, starts) {
      split("", defs); fence = ""
      for (i = 1; i <= nl; i++) {
        if (step(line[i])) continue
        if (cur ~ opener) { open_fence(i); continue }
        if (cur !~ def) continue
        t = trim(cur); k = index(t, "]:"); label = tolower(substr(t, 2, k - 2))
        url = trim(substr(t, k + 2))
        # A destination in angle brackets may hold a space; otherwise it ends at one.
        if (url ~ /^</) { sub(/^</, "", url); sub(/>.*$/, "", url) } else sub(/[[:space:]].*$/, "", url)
        # A definition that names an SVG counts wherever another of its label
        # sits. Markdown uses the first, but this pattern also matches lines
        # Markdown does not read as definitions, so picking one by position
        # can hide a diagram. A label defined as both reads as a diagram.
        if (!(label in defs) || tolower(url) ~ /\.svg([?#]|$)/) defs[label] = url
      }
      fence = ""; want = 0; cap = ""
      for (i = 1; i <= nl; i++) {
        inside = step(line[i])
        if (ended) { want = 1; at = opened; cap = "" }
        if (inside) continue
        if (want && cap == "" && cur ~ /^[[:space:]]*$/) continue
        if (want && cap == "" && cur ~ /^[[:space:]]*\*[^*[:space:]]/) { cap = trim(cur); continue }
        starts = (lc ~ image || lc ~ html || svg_ref(cur))
        # A caption runs to a blank line, a fence or the next diagram.
        if (want && cap != "" && cur !~ /^[[:space:]]*$/ && cur !~ opener && !starts) { cap = cap " " cur; continue }
        flush()
        if (cur ~ opener) { open_fence(i); continue }
        if (cur ~ def) continue
        if (starts) { want = 1; at = i; cap = "" }
      }
      if (fence != "" && mermaid) { want = 1; at = opened; cap = "" }
      flush()
      nl = 0; fence = ""
    }
    BEGIN {
      opener = "^[[:space:]]*(```|~~~)"; image = "!\\[.*\\]\\([^)]*\\.svg[^)]*\\)"
      html = "<img[^>]*src=[\"\047]?[^\"\047 >]*\\.svg"
      bang = "!\\[[^]]*\\]"; second = "^\\[[^]]*\\]"
      def = "^[[:space:]]*\\[[^]]+\\]:"
    }
    FNR == 1 { if (path != "") page_end(); path = FILENAME }
    { line[++nl] = $0 }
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

# The caption's sources, one per line, as paths from the repository root,
# each followed by a tab and the heading anchor it cites, or nothing: links
# resolve from the page, code spans from the root. A URL, an anchor alone, a
# branch, a glob or a home path is not a source. An anchor is kept only on a
# Markdown file, where it names a section; on any other file it is dropped, and
# the file is cited whole (#836).
# shellcheck disable=SC2016 # the backticks below are Markdown, not commands
caption_source_refs() {
  local page="$1" caption="$2" target span anchor
  while IFS= read -r target; do
    target="${target#<}" target="${target%>}" # a destination with a space is <bracketed>
    anchor=""
    [[ "$target" != *'#'* ]] || anchor="${target#*#}"
    target="${target%%#*}"
    case "$target" in '' | *://* | mailto:*) continue ;; esac
    case "$target" in *.md | *.MD | *.Md | *.mD) ;; *) anchor="" ;; esac
    printf '%s\t%s\n' "$(normalize_path "$(dirname "$page")/$target")" "$anchor"
  done < <(grep -oE '\]\([^)]+\)' <<<"$caption" | sed -e 's/^](//' -e 's/)$//' || true)
  while IFS= read -r span; do
    case "$span" in *[[:space:]]* | *'*'* | '~'* | *://* | origin/*) continue ;; */* | *.[A-Za-z]*) ;; *) continue ;; esac
    printf '%s\t\n' "$(normalize_path "$span")"
  done < <(grep -oE '`[^`]+`' <<<"$caption" | tr -d '`' || true)
}

# The caption's sources as paths alone, one per line.
caption_sources() {
  caption_source_refs "$1" "$2" | cut -f1
}

# Prints the section of the Markdown on stdin that the heading anchor names:
# its heading and every line up to the next heading of the same or a higher
# level. The anchor is matched as GitHub derives one from a heading's text
# (lower case, ASCII letters, digits, spaces, hyphens and underscores kept,
# each space a hyphen, a repeated heading numbered -1, -2 and on), for ATX
# (`## Text`) and setext (`Text` over `===` or `---`) headings alike. A line
# inside a fenced code block, an HTML comment or an HTML block is not a
# heading; an HTML block ends at a blank line, as GitHub ends one. Returns 1
# when no heading matches, so a section that is gone is never read as one that
# is unchanged. Letters outside ASCII are dropped from the slug, so an anchor
# that holds one matches nothing and is reported as not there. Inline markup
# is not rendered first: a heading that holds a link slugs its target too.
markdown_section() {
  awk -v want="$(tr '[:upper:]' '[:lower:]' <<<"$1")" '
    function indent_off(s) { sub(/^ ? ? ?/, "", s); return s }
    function run_of(s, c,   n) { n = 0; while (substr(s, n + 1, 1) == c) n++; return n }
    function flush() { if (on && pn) printf "%s", pbuf; pbuf = ""; pn = 0; para = "" }
    function slugify(t,   s, n) {
      sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
      s = tolower(t)
      gsub(/[^a-z0-9 _-]/, "", s); gsub(/ /, "-", s)
      if (s in seen) { n = ++seen[s]; s = s "-" n } else seen[s] = 0
      return s
    }
    # A heading of this level and text: ends the section or starts it.
    function heading(level, text,   s) {
      if (on && level <= depth) { stop = 1; return 1 }
      s = slugify(text)
      if (!on && s == want) { on = 1; depth = level; found = 1 }
      return 0
    }
    {
      line = $0; t = indent_off(line)
      if (fl) {
        if (on) print line
        n = run_of(t, fc)
        if (n >= fl && substr(t, n + 1) ~ /^[ \t]*$/) fl = 0
        next
      }
      if (comment) { if (on) print line; if (index(line, "-->")) comment = 0; next }
      if (html) {
        if (line !~ /^[ \t]*$/) { if (on) print line; next }
        html = 0
      }
      if (line ~ /^[ \t]*$/) { flush(); run = ""; if (on) print line; next }
      if (run == "para" && line ~ /^ ? ? ?(=+|-+)[ \t]*$/) {
        if (heading(index(line, "=") ? 1 : 2, para)) exit
        if (on) { printf "%s", pbuf; print line }
        pbuf = ""; pn = 0; para = ""; run = ""
        next
      }
      c = substr(t, 1, 1)
      if (c == "`" || c == "~") {
        n = run_of(t, c)
        if (n >= 3 && (c == "~" || index(substr(t, n + 1), "`") == 0)) {
          flush(); run = ""; fc = c; fl = n
          if (on) print line
          next
        }
      }
      if (line ~ /^ ? ? ?#+([ \t]|$)/) {
        level = run_of(t, "#")
        if (level <= 6) {
          flush(); run = ""
          text = substr(t, level + 1)
          sub(/[ \t]+#+[ \t]*$/, "", text)
          if (heading(level, text)) exit
          if (on) print line
          next
        }
      }
      if (run != "para" && t ~ /^<[A-Za-z\/?!]/) {
        flush(); run = ""
        if (substr(t, 1, 4) != "<!--") html = 1
        else if (!index(substr(t, 5), "-->")) comment = 1
        if (on) print line
        next
      }
      tt = t; gsub(/[ \t]/, "", tt)
      if (tt ~ /^(---+|\*\*\*+|___+)$/) { flush(); run = ""; if (on) print line; next }
      if (t ~ /^([-*+]|[0-9]+[.)])([ \t]|$)/ || t ~ /^[>|]/) { flush(); run = "block"; if (on) print line; next }
      if (run == "block") { if (on) print line; next }
      if (run != "para" && line ~ /^(    |\t)/) { run = "code"; if (on) print line; next }
      run = "para"; pbuf = pbuf line "\n"; pn++; para = para (pn > 1 ? " " : "") t
    }
    END { if (!stop) flush(); exit (found ? 0 : 1) }
  '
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
