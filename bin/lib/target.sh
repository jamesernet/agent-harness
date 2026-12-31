# shellcheck shell=bash
# llmctx-hook: target.sh from jamesernet/agent-harness
# Which directory does a shell command act on?
#
# Both Claude hooks have to answer this, and both used to answer it separately.
# The parsing was byte-identical in places and had diverged in one behaviour
# (see "THE ONE DIVERGENCE" below), while only one copy carried the record of
# the bugs that produced its current form. That record is now here, with the
# code it explains.
#
# Bash 3.2 (macOS) — no associative arrays, no `declare -g`.
#
# INTERFACE
#
#   llmctx_target_from_command "<command text>"
#   llmctx_target_action_statements "<command text>"   (one statement per line, nothing removed)
#   llmctx_target_strip_quotes "<statement>"   (quotes and escapes removed, a quoted span kept one word)
#   $LLMCTX_GIT_GLOBAL_OPTS_RE   (an ERE fragment, see below)
#   $LLMCTX_CMD_PREFIX_RE        (an ERE fragment, see below)
#   $LLMCTX_CMD_LEAD_RE          (an anchored ERE: a statement's start up to its verb)
#   llmctx_target_push_words "<the words after push>"   (what a push names, set in LLMCTX_PUSH_*)
#   llmctx_target_refspec "<refspec>"   (one refspec as git reads it, set in LLMCTX_REF_*)
#   $LLMCTX_REDIRECT_RE          (an anchored ERE: a redirect word)
#   llmctx_target_tool "<tool_name>"   (the Claude Code tool a runner's name stands for, set in LLMCTX_TOOL)
#
# The two push functions are described under "WHAT A PUSH NAMES" below.
#
# llmctx_target_from_command prints the directory the command names, or nothing
# when it cannot tell. "Cannot tell" is a first-class answer and the caller must
# handle it.
# Heredoc bodies are not read for it when the whole command only writes text;
# llmctx_target_without_heredocs names those shapes and the known limits.
#
# What this does NOT decide, deliberately, because the two callers need
# different answers:
#
#   * whether the path exists. branch-gate.sh needs somewhere real for
#     `git -C` to stand and applies its own `-d` test; account-gate.sh
#     prefix-matches a path that may not exist yet and canonicalises instead.
#   * whether a relative path is resolved, and against what. A relative result
#     is returned as written; the caller resolves it against the payload cwd,
#     which is the only cwd either hook may trust.
#
# WHICH REPOSITORY, not which directory. `--git-dir=<x>/.git` names a
# repository, so the answer is `<x>` -- the directory CONTAINING it, because
# `rev-parse --show-toplevel` is fatal from inside a `.git` (measured), and
# that call is the first thing branch-gate.sh makes with this answer; the
# git dir itself would make it exit 0, which is the bypass this closes (#103).
# A git dir not named `.git` -- bare, or `--separate-git-dir` -- has no work
# tree to contain it, so the git dir is returned as-is and the callers'
# `--show-toplevel` fails as it would anyway.
#
# `--work-tree=<w>` on its own is NOT read, deliberately. Without `--git-dir`
# git still discovers the repository from the cwd and only takes the files
# from `<w>`, so the repository being acted on is unchanged -- and alongside
# `--git-dir` the git dir has already decided. Reading it would answer a
# question nobody asked ("where are the files") with the name of a variable
# the branch does not live in.
#
# This is string work throughout. No eval, no shell parser. Where it cannot
# tell, it says so and the caller falls back — which is the safe direction for
# both hooks, since both fail open.

# The tilde is held in a variable: shellcheck reads a quoted literal `~` as a
# failed expansion (SC2088), but this matches a tilde someone typed, rather
# than asking the shell for $HOME.
llmctx_target_tilde="~"

# `cd ~/x` is written far more often than the expanded path. Expanding a
# leading `~/` keeps this to string work rather than eval.
# What a shell allows in FRONT of a verb, as an ERE fragment for the action
# matchers: `sudo`/`doas`/`command`/`exec`/`nohup`/`nice`/`ionice`/`time` with
# their own flags and a flag's separate value, `timeout` with its duration,
# `env` with assignments, and a bare `K=V` assignment. Zero or more, each
# ending in whitespace, so it slots between a statement start and the verb.
#
# One definition, three consumers. This was written three times -- in
# branch-gate.sh's gate, in irreversible-gate.sh, and (as awk) in the
# resolver below -- and each copy was found to miss a different spelling. The
# review of #103 found `sudo -u root git --git-dir=…` still walking past the
# branch guard after the resolver had learned it, which is the same bug one
# door over for the third time. It is defined here, beside the resolver that
# answers the other half of the question.
# shellcheck disable=SC2034  # consumed by the hooks that source this file
LLMCTX_CMD_PREFIX_RE='((sudo|doas|command|exec|nohup|nice|ionice|time)[[:space:]]+(-[^[:space:]]+[[:space:]]+([^-[:space:]][^[:space:]]*[[:space:]]+)?)*|timeout[[:space:]]+(-[^[:space:]]+[[:space:]]+)*[^-[:space:]][^[:space:]]*[[:space:]]+|env[[:space:]]+(-[^[:space:]]+[[:space:]]+|[^[:space:]]+=[^[:space:]]*[[:space:]]+)*|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'

# A statement's start up to its verb, as the action matchers anchor on it: the
# prefixes above, then optionally `op run --` and the prefixes again, then any
# directory in front of the verb (`/usr/bin/git`). `op run --` passes the
# following command through; the explicit separator is recognised without
# evaluating op. Append the verb: "${LLMCTX_CMD_LEAD_RE}git[[:space:]]+".
#
# The branch, irreversible and Codex gates each wrote this line as their own
# `prefix_re`, the same text three times (#484). The outward gate does not use
# it: a wrapper it does not know, `op run --` included, is "cannot tell" there,
# so its `verb_re` skips the prefixes alone.
# shellcheck disable=SC2034  # consumed by the hooks that source this file
LLMCTX_CMD_LEAD_RE="^[[:space:]]*${LLMCTX_CMD_PREFIX_RE}(([^[:space:]]*/)?op[[:space:]]+run[[:space:]]+--[[:space:]]+${LLMCTX_CMD_PREFIX_RE})?([^[:space:]]*/)?"

# Global options git accepts between `git` and the subcommand, with their
# actual arity (#592): a flag must never eat the subcommand as a value and
# restart at a later remote or ref named `push`. --exec-path only continues
# with =<path>; its bare form prints a path and exits. --shallow-file only
# takes a separate value, as do -C and -c. Keep --super-prefix for older Git.
# Query options (help, version and the *-path/list-cmds queries), unknown
# options, and a global -- do not lead to a subcommand, so are not skipped.
# Checked with Git 2.98.0 and git.c's handle_options (also Git 2.39.5).
# An ERE fragment for the ACTION matchers, kept beside the target resolver
# on purpose: `git -C <dir>` is the spelling this library resolves most
# carefully, and for months it was the one
# spelling the branch guard's matcher could not see (#79). Zero or more
# options, each ending in whitespace, so it slots between `git[[:space:]]+`
# and the subcommand. What follows it must be the whole subcommand word:
# anchor on whitespace or end, never `\b`, because `-` is a word boundary and
# `commit\b` matches `commit-graph` and `commit-tree`.
# shellcheck disable=SC2034  # consumed by the hooks that source this file
LLMCTX_GIT_GLOBAL_OPTS_RE='(-[Cc][[:space:]]+[^[:space:]]+[[:space:]]+|-[pP][[:space:]]+|--(paginate|no-pager|bare|no-replace-objects|no-lazy-fetch|no-optional-locks|no-advice|literal-pathspecs|no-literal-pathspecs|glob-pathspecs|noglob-pathspecs|icase-pathspecs)[[:space:]]+|--(git-dir|work-tree|namespace|config-env|attr-source|super-prefix)(=[^[:space:]]*|[[:space:]]+[^[:space:]]+)[[:space:]]+|--shallow-file[[:space:]]+[^[:space:]]+[[:space:]]+|--exec-path=[^[:space:]]*[[:space:]]+)*'

# A statement with its quotes and backslashes removed, for the ACTION matchers:
# `"git" push` and `\git push` both run git. Whitespace inside a
# quoted span that closes becomes `_`, so the span stays one word: in
# `git -c "user.name=a b" commit` the fragment above takes `user.name=a_b` for
# -c's value, where removing the quotes alone left `b` to read as the
# subcommand (#413). An escaped quote is a character, not a quote, and is
# removed; inside double quotes it does not close the span. An escaped
# backslash outside quotes leaves one backslash, as the shell does, where `tr`
# removed both. A quote that does not close in the statement -- the reader
# splits on `;` even inside quotes -- is removed and its text kept as words, as
# before. A `#` that is escaped or quoted cannot start a comment, so it is
# left as `\#` for llmctx_target_push_words to read as a character (#545). So
# is a bare `#` that begins what is written of a word a quote or an escape
# began: `""#x` is the word `#x` to the shell, the empty quote having begun it
# (#587). A complete word that normalizes empty becomes `_` at its boundary, keeping
# its argument position without changing concatenations such as git"".
# Escaped spaces and tabs stay in their word too (#595). With
# --require-closed, an unfinished quote returns nonzero after printing the
# same text: action matchers retain it, but it cannot prove a dry run. Quotes
# after a real comment boundary do not affect that status.
llmctx_target_strip_quotes() { # <statement> [--require-closed]
  printf '%s' "$1" | LC_ALL=C awk -v sq="'" -v require_closed="${2:-}" 'BEGIN { RS = "\001" } {
    # mid: a quote or an escape began the word the shell is in, even where
    # that wrote nothing.
    s = $0; n = length(s); out = ""; i = 1; mid = 0; word_start = 0
    while (i <= n) {
      c = substr(s, i, 1)
      if (c == "#" && !mid && (out == "" || substr(out, length(out)) ~ /[ \t\n]/)) comment = 1
      if (c == "\\") {
        d = substr(s, i + 1, 1)
        if (d == "#") out = out "\\#"
        else if (d ~ /^[ \t]$/) out = out "_"
        else if (d != "\"" && d != sq) out = out d
        # A backslash before a newline joins two lines and begins no word.
        if (d != "\n") mid = 1
        i += 2
        continue
      }
      if (c == "\"" || c == sq) {
        # The closing quote: inside double quotes a backslash escapes the next
        # character, so `\"` does not close the span.
        j = i + 1
        while (j <= n && substr(s, j, 1) != c) {
          if (c == "\"" && substr(s, j, 1) == "\\") j++
          j++
        }
        mid = 1
        if (j > n) { if (!comment) unclosed = 1; i++; continue }
        span = substr(s, i + 1, j - i - 1)
        gsub(/\\/, "", span)
        gsub("[\"" sq "]", "", span)
        gsub(/[ \t\n]/, "_", span)
        # A loop, not gsub: awks read backslashes in a replacement differently.
        t = ""
        while ((k = index(span, "#")) > 0) { t = t substr(span, 1, k - 1) "\\#"; span = substr(span, k + 1) }
        span = t span
        out = out span
        i = j + 1
        continue
      }
      if (c == "#" && mid && (out == "" || substr(out, length(out)) ~ /[ \t\n]/)) out = out "\\"
      if (c ~ /[ \t\n]/) {
        if (mid && !unclosed && length(out) == word_start) out = out "_"
        mid = 0; word_start = length(out) + 1
      }
      out = out c
      i++
    }
    if (mid && !unclosed && length(out) == word_start) out = out "_"
    printf "%s", out
    if (unclosed && require_closed == "--require-closed") exit 1
  }'
}

# The shell expands $HOME and ${HOME} to the same directory as ~, and the hook
# runs with the session's HOME (#136). A path spelled $HOME/... must resolve
# exactly like ~/... or the two spellings get judged against different roots.
llmctx_target_expand_home() {
  case "$1" in
    "$llmctx_target_tilde") printf '%s\n' "$HOME" ;;
    "$llmctx_target_tilde"/*) printf '%s\n' "$HOME/${1#"$llmctx_target_tilde"/}" ;;
    '$HOME') printf '%s\n' "$HOME" ;;
    '$HOME'/*) printf '%s\n' "$HOME/${1#'$HOME'/}" ;;
    '${HOME}') printf '%s\n' "$HOME" ;;
    '${HOME}'/*) printf '%s\n' "$HOME/${1#'${HOME}'/}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

llmctx_target_strip_slashes() {
  local p="$1"
  while [[ "$p" == */ && "$p" != "/" ]]; do p="${p%/}"; done
  printf '%s\n' "$p"
}

# Resolve symlinks and `..` through the deepest ancestor that EXISTS, then
# re-append the part that does not yet (a new file's parent may be new).
#
# Any caller comparing two paths needs this, and comparing paths is what every
# consumer of this library does: `/var` and `/private/var` are the same
# directory on macOS, so a prefix test between an uncanonicalised path and a
# `git rev-parse --show-toplevel` result is wrong in whichever direction the
# symlink was not followed. That is not a hypothetical — it is the first thing
# that fails when you write a test with mktemp on a Mac.
llmctx_target_canonical() {
  local p="$1" rest="" dir
  p="$(llmctx_target_strip_slashes "$p")"
  dir="$p"
  while [[ ! -d "$dir" && "$dir" != "/" && -n "$dir" ]]; do
    rest="/$(basename "$dir")$rest"
    dir="$(dirname "$dir")"
  done
  if [[ -d "$dir" ]]; then
    dir="$(cd "$dir" 2>/dev/null && pwd -P)" || dir="$p"
    printf '%s\n' "$(llmctx_target_strip_slashes "$dir$rest")"
  else
    printf '%s\n' "$p"
  fi
}

# The place a file tool reaches through an absolute path (#810), which
# llmctx_target_canonical does not always print. It resolves symlinks only up
# to the deepest directory that exists and keeps the rest as written, so:
#
#   * a symlink in the last component, to a file or to nothing yet, is kept,
#     though a read or a write through it lands on its target;
#   * `<name>/..` after a directory that does not exist is kept. The kernel
#     cannot resolve it, but a tool that normalises a path as text reaches
#     where the text says. Bash's `cd` refuses it, so for a Bash call this
#     refuses a command that would fail.
#
# This follows both, as often as they recur, and gives up after 40 passes,
# about the kernel's own limit on links (32 on macOS, 40 on Linux), printing the
# path it has. A link's target is resolved as the kernel resolves it, through
# the directories that exist, so `cd -P`: in `dl/../x.py`, where `dl` is itself
# a link, `..` is the parent of where `dl` points, not of `dl`.
#
# It is not llmctx_target_canonical's job, because the other callers need a
# link to a file kept as written: `rm -rf <link>` removes the link and not what
# it points at, and irreversible-gate.sh judges the link's own place. A final
# link to a directory is already resolved there, as it was before this
# function. Only account-gate.sh calls this, and it judges the named path first.
llmctx_target_reached() { # <absolute path>
  local p="$1" dir rest comp out hops parts=()
  for ((hops = 0; hops < 40; hops++)); do
    p="$(llmctx_target_strip_slashes "$p")"
    dir="$p" rest=""
    while [[ ! -d "$dir" && "$dir" != "/" && -n "$dir" ]]; do
      rest="/$(basename "$dir")$rest"
      dir="$(dirname "$dir")"
    done
    if [[ ! -d "$dir" ]] || ! dir="$(cd -P "$dir" 2>/dev/null && pwd -P)"; then
      break
    fi
    out=""
    IFS=/ read -r -a parts <<<"${rest#/}" || true
    for comp in ${parts[@]+"${parts[@]}"}; do
      case "$comp" in
        "" | .) ;;
        ..) if [[ -n "$out" ]]; then out="${out%/*}"; else dir="$(dirname "$dir")"; fi ;;
        *) out="$out/$comp" ;;
      esac
    done
    p="${dir%/}$out"
    [[ -n "$p" ]] || p="/"
    # A climb can land in directories that exist, whose symlinks are then
    # resolved by the next pass.
    [[ "/$rest/" != */../* ]] || continue
    [[ -L "$p" ]] || break
    comp="$(readlink "$p")" || break
    case "$comp" in
      /*) p="$comp" ;;
      *) p="$(dirname "$p")/$comp" ;;
    esac
  done
  printf '%s\n' "$p"
}

# Both scope and action readers see the command a continued line spells.
# Preserve an even trailing backslash run; an odd one escapes the newline.
llmctx_target_join_continued_lines() {
  awk '
    {
      n = length($0); slashes = 0
      while (n > 0 && substr($0, n, 1) == "\\") { slashes++; n-- }
      if (slashes % 2) printf "%s", substr($0, 1, length($0) - 1)
      else print
    }'
}

# Command substitutions are removed FIRST. A `cd` inside `$( )` or backticks
# runs in a subshell whose directory never reaches the outer command, so
# honouring it would scope a guard to a directory the write never touches —
# `git commit -m "$(cd /elsewhere && pwd)"` must still be judged where the
# commit lands. One level is unwound, which is what gets written; anything
# deeper leaves a `cd` that fails the caller's checks and falls through.
#
# Separators then become newlines, which makes each statement a line and keeps
# this to `sed`: no eval, no parser.
#
# `sed -E`, not BRE. BSD sed — which is what macOS ships, and this repo
# supports macOS first — has no `\|` alternation in basic expressions, so a BRE
# form matched nothing here and silently fell through. It failed open, which is
# the safe direction, but it also meant the fix did nothing at all on the
# machine it was written on.
llmctx_target_statements() {
  printf '%s' "$1" |
    sed -E -e 's/\$\([^()]*\)//g' -e 's/`[^`]*`//g' |
    tr ';&|()' '\n\n\n\n\n'
}

# The command text without its heredoc bodies: `cat > notes.md <<'EOF'` followed
# by a line reading `git push --force` writes a file.
#
# Dropping a line means nobody judges it, so a body is dropped only when its
# closing line is certain and the line that opened it ends at the same nesting
# as its `<<`. When a heredoc fails either test, the whole text is kept: where
# the next one starts is a guess. `<<` in quotes, in a comment,
# in `$(( ))` or as part of `<<<` opens nothing. The first version matched
# `<<word` anywhere, and `cat <<<foo` hid every later line from the
# irreversible-action gate (#190).
#
# A body a shell reads is commands, not data, and the ways to have one read it
# cannot be listed: `bash <<EOF`, `\. /dev/stdin <<EOF`, `ba\sh`, `python3 -`,
# `cat <<EOF | sh`, a script or a git hook the heredoc writes and the next line
# runs, a function piped to a shell. A list of them was tried and broken by
# review (#181). So bodies are dropped only when the WHOLE command is one of the
# shapes agents use to write text, and nothing in it can run a body: every line
# outside the bodies is a heredoc into `cat`, `tee`, `git commit` or
# `gh pr|issue create|comment|edit` -- directly, or as `-m "$(cat <<'EOF'` with
# `)"` on the line after the body -- or `cd`, an assignment, `mkdir`, `echo`,
# `set -C` (noclobber) or `git add`, joined by `&&` or `;`. Anything else, and
# the text is kept whole, as it was read before #181. So is a command that writes a file through a
# heredoc and also runs `git` or `gh`: the file may be a hook or a config
# value (`core.fsmonitor`) that they run.
#
# Noclobber setup is accepted only beside top-level quoted bodies: the newly
# recognised shape must not hide unquoted expansions or commands exposed by
# Bash 3.2 ending a nested message body early (#591).
# KNOWN LIMITS. A substitution inside an unquoted body runs, and bash 3.2 can
# end a body inside `$( )` early at an unbalanced `)`. A body written to a file
# that something outside this command runs, such as `cat >> ~/.zshenv`, is not
# judged here. Before #181 the directory resolver read its lines as statements;
# the irreversible-action gate never did.
#
# `st` is the stack of what encloses the current character: s '…', e $'…',
# d "…", b `…`, v ${…}, p ( ), a (( )), n a parenthesis inside (( )), r $[ ].
# It is a stack because the usual commit message is a heredoc inside `"$( )"`.
# `$[ ]` is arithmetic in bash 3.2 and zsh; `$[1<< x ]` opens no heredoc.
llmctx_target_without_heredocs() {
  printf '%s\n' "$1" | awk -v sq="'" '
    BEGIN {
      # A word with nothing in it that runs: no substitution, glob or operator.
      v = "[$]([{][A-Za-z_][A-Za-z0-9_]*[}]|[A-Za-z_][A-Za-z0-9_]*)"
      w = "([A-Za-z0-9_./~+@%:,=-]|" v "|\"([^\"$`\\\\]|" v ")*\"|" sq "[^" sq "]*" sq ")+"
      arg = "([ \t]+" w "|[ \t]+[0-9]*>>?[ \t]*" w "|>>?[ \t]*" w ")"
      here = "([ \t]*<<-?[ \t]*(" sq "[^" sq "]+" sq "|\"[^\"$`\\\\]+\"|[\\\\]?[A-Za-z0-9_.-]+))"
      stmt = "(cd([ \t]+" w ")?|[A-Za-z_][A-Za-z0-9_]*=" w "?|mkdir([ \t]+" w ")+|echo" arg "*|set[ \t]+-C|git([ \t]+-C[ \t]+" w ")?[ \t]+add([ \t]+" w ")*)"
      pre = "^[ \t]*(" stmt "[ \t]*(&&|;)[ \t]*)*"
      t_noclobber = pre "set[ \t]+-C([ \t]*(&&|;|$)|[ \t]+#)"
      msg = "(git([ \t]+-C[ \t]+" w ")?[ \t]+commit|gh[ \t]+(pr|issue)[ \t]+(create|comment|edit))"
      t_write = pre "(cat|tee|" msg ")(" arg "|" here ")*[ \t]*$"
      t_msg = pre msg arg "*[ \t]+(-m|--message|-t|--title|-b|--body)(=|[ \t]*)\"[$][(][ \t]*cat" here "[ \t]*$"
      t_close = "^[ \t]*[)]\"" arg "*[ \t]*$"
      # A comment starts only at a word boundary: `echo a#b; x` runs x.
      t_plain = "^[ \t]*(#.*|" stmt "[ \t]*((&&|;)[ \t]*" stmt "[ \t]*)*(&&|;)?([ \t]+#.*)?)?[ \t]*$"
    }
    function push(c) { st = st c }
    function pop() { st = substr(st, 1, length(st) - 1) }
    # Reads the delimiter word that starts at i, records it, returns its end.
    function delimiter(line, i,    c, q, w, dash, quoted) {
      if (substr(line, i, 1) == "-") { dash = 1; i++ }
      while (substr(line, i, 1) ~ /[ \t]/) i++
      for (; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (q != "") { if (c == q) q = ""; else w = w c }
        else if (c == sq || c == "\"") { q = c; quoted = 1 }
        else if (c == "\\") { quoted = 1; i++; w = w substr(line, i, 1) }
        else if (c ~ /[ \t;&|<>()`]/) break
        else w = w c
      }
      if (w != "") { delim[++pending] = w; tabs[pending] = dash; at[pending] = st; literal[pending] = quoted }
      return i - 1
    }
    function scan(line,    i, n, c, t, prev) {
      n = length(line); prev = " "; continued = 0
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        t = st == "" ? "" : substr(st, length(st), 1)
        if (t == "s") { if (c == sq) pop() }
        else if (t == "r") { if (c == "[") push("r"); else if (c == "]") pop() }
        else if (c == "\\") { if (i == n) continued = 1; i++ }
        else if (t == "e") { if (c == sq) pop() }
        else if (c == "\"") { if (t == "d") pop(); else push("d") }
        else if (c == "`") { if (t == "b") pop(); else push("b") }
        else if (substr(line, i, 3) == "$((") { push("a"); i += 2 }
        else if (substr(line, i, 2) == "$(") { push("p"); i++ }
        else if (substr(line, i, 2) == "${") { push("v"); i++ }
        else if (substr(line, i, 2) == "$[") { push("r"); i++ }
        else if (t == "v" && c == "}") pop()
        else if (t == "v" && c == sq) { if (st ~ /dv+$/) lost = 1; else push("s") }
        else if (t == "v") { }
        else if (t == "d") { }
        else if (c == sq) push(prev == "$" ? "e" : "s")
        else if (c == "(") {
          if (t == "a" || t == "n") push("n")
          else if (substr(line, i, 2) == "((") { push("a"); i++ }
          else push("p")
        }
        else if (c == ")") {
          if (t == "a" && substr(line, i, 2) == "))") i++
          if (t == "a" || t == "n" || t == "p") pop()
        }
        else if (t == "a" || t == "n") { }
        else if (c == "#" && prev ~ /[ \t;&|(`]/) return
        else if (substr(line, i, 3) == "<<<") i += 2
        else if (substr(line, i, 2) == "<<") i = delimiter(line, i + 2)
        prev = c
      }
    }
    # The line that closes heredoc k, searching from line i; 0 when there is none.
    # Inside a substitution it is also 0 after a line that might end the body
    # early: shells differ on `EOF)` and on an indented `EOF`.
    function closing(k, i,    l) {
      for (; i <= NR; i++) {
        l = text[i]
        if (tabs[k]) sub(/^\t+/, "", l)
        if (l == delim[k]) return i
        if (at[k] == "") continue
        sub(/^[ \t]+/, "", l)
        if (index(l, delim[k]) == 1 || (at[k] ~ /b/ && l ~ /`/)) return 0
      }
      return 0
    }
    { text[NR] = $0; if (index($0, "<<")) any = 1 }
    # fits stays 1 while every line outside the bodies has one of the shapes
    # above; a message heredoc must be followed by its `)"` line. A file a
    # heredoc writes can be a git hook or git config, which `git add`,
    # `git commit` and `gh` run, so a command doing both keeps its text.
    END {
      fits = any
      for (i = 1; i <= NR && fits; i++) {
        line = text[i]
        if (line ~ t_noclobber) noclobber = 1
        if (line ~ /(^|[^A-Za-z0-9_.-])(git|gh)([ \t]|$)/) runsgit = 1
        scan(line)
        if (lost || continued) { fits = 0; break }
        if (!pending) {
          if (!(line ~ t_plain || (i == close_at && line ~ t_close))) fits = 0
          continue
        }
        if (st == "" && line ~ t_write) {
          inmsg = 0
          if (line ~ />|(^|[ \t;&])tee([^A-Za-z0-9_.-]|$)/) writes = 1
        }
        else if (pending == 1 && st == "dp" && line ~ t_msg) { inmsg = 1; nestedmsg = 1 }
        else { fits = 0; break }
        for (k = 1; k <= pending; k++) {
          end = at[k] == st ? closing(k, i + 1) : 0
          if (!end) { fits = 0; break }
          if (!literal[k]) unquoted = 1
          for (j = i + 1; j <= end; j++) body[j] = 1
          i = end
        }
        pending = 0
        if (inmsg) close_at = i + 1
      }
      if (writes && runsgit) fits = 0
      if (noclobber && (unquoted || nestedmsg)) fits = 0
      for (i = 1; i <= NR; i++) if (!fits || !body[i]) print text[i]
    }'
}

# Statements for ACTION matching retain substitutions and backticks.
# llmctx_target_statements strips `$( )` and backticks because
# a `cd` inside a substitution cannot move the outer command — that is a fact
# about shell STATE. A `git push --force` inside one still pushes — that is a
# SIDE EFFECT, and the hook that judges actions must see it. The `(` in the
# separator set already starts a new statement at `$(`; the backtick is added
# so `\`git push --force\`` is seen the same way.
# A statement may also begin with a shell keyword or a brace that the matchers
# below would otherwise see as the verb: `if x; then git push --force; fi`,
# `for r in a; do rm -rf $r; done`, `{ git push --force; }`, `! rm -rf /`.
# Those are stripped from the front of each statement, repeatedly, so the
# verb is what follows them. Braces are not separators -- `${HOME}` must stay
# whole -- so only a LEADING brace is removed. BSD sed takes the label and the
# branch as separate expressions.
#
# Heredoc bodies are data and are dropped first. Join escaped newlines before
# splitting: an odd trailing backslash continues the command, an even run does not.
llmctx_target_action_statements() {
  llmctx_target_without_heredocs "$1" |
    llmctx_target_join_continued_lines |
    tr ';&|()`' '\n\n\n\n\n\n' |
    sed -E -e ':a' -e 's/^[[:space:]]*([{}]|(then|do|else|elif|if|while|until|!)([[:space:]]+|$))//' -e 'ta'
}

# A plain variable assigned in the SAME command text. This is the dominant way
# an agent addresses a worktree — the path is long, so it goes in a variable
# first — and it defeated every earlier rule: the `cd` capture returns the
# literal `$WT`, which is not a directory, so the scope fell back to the
# session cwd. The result was a commit in a feature worktree judged against
# whatever the PRIMARY checkout had checked out. Under a worktree-per-session
# flow the primary checkout sits on the trunk by design, so that denied every
# commit from every worktree, and the message pointed at branching when the
# session had already branched.
#
# Still a lookup rather than an evaluation: the assignment is literally present
# in the text. Only a bare `$VAR` / `${VAR}` is honoured — a variable built
# from other variables, or set in an earlier tool call, is not visible here and
# correctly yields nothing. Assignments are read only at the start of a
# statement, so `--flag=x` is not mistaken for one. First wins, as the shell does.
llmctx_target_assigned_value() {
  local cmd="$1" var="$2"
  llmctx_target_statements "$cmd" |
    sed -E -n "s/^[[:space:]]*${var}=[\"']?([^\"']*[^\"' ])[\"']?[[:space:]]*\$/\1/p" | head -1
}

# One global option's value, in either spelling git accepts: `--opt=value`
# or `--opt value`, anywhere among the other global options after `git`.
# Deliberately `[^[:space:]]+`: a quoted path containing a space truncates to
# a non-directory and every caller's own existence test then rejects it, which
# is "cannot tell" reached by a different road. Capturing it properly needs a
# tokenizer, and a guard that half-parses shell is wrong in both directions.
# The value of one Git global option or its GIT_DIR environment assignment.
# Options use either spelling Git accepts
# (`--opt=value`, `--opt value`), from the last statement whose VERB is git.
#
# Two things it insists on, because without them a commit message sets the
# scope. The git word must be the statement's verb, behind at most the
# prefixes a shell allows -- so `echo git --git-dir=/x` is echo's business.
# And the option must come BEFORE the subcommand, which is where git's global
# options live -- so `git commit -m "use --git-dir=/evil/.git"` is a message.
# Scanning stops at the first word that is not an option or an option's value;
# that word is the subcommand.
#
# Deliberately whitespace-delimited: a quoted path containing a space
# truncates to a non-directory, every caller's own existence test rejects it,
# and that is "cannot tell" reached by a different road. Capturing it properly
# needs a tokenizer, and a guard that half-parses shell is wrong in both
# directions. Git-directory queries retain the last matching statement.
# The -C query below only fills gaps in the existing single-target spelling.
llmctx_target_git_value() { # <command text> <--option|-C|GIT_DIR>
  llmctx_target_statements "$1" | awk -v opt="$2" '
    # Decode one whitespace-delimited literal word, never evaluating it. Keep
    # quotes and backslashes that are data inside another quote context.
    # An unfinished word (including a quoted path with spaces) stays unknown.
    function value_start(v) { return v == "" || v == opt "=" || v == "GIT_DIR=" }
    function literal_tilde(v,    before) {
      if (v == "" || substr(v, length(v), 1) != "~") return v
      before = substr(v, 1, length(v) - 1)
      if (substr(v, length(v), 1) == "~" && value_start(before)) return before "./~"
      return v
    }
    function word(v,    out, quote, n, c, nextc, single, tail, parameter, width, home_at) {
      out = ""; quote = ""; single = sprintf("%c", 39); word_unknown = 0; home_at = 0
      for (n = 1; n <= length(v); n++) {
        c = substr(v, n, 1)
        if (quote == single) {
          if (c == single) quote = ""
          else { if ((c == "~" || c == "$") && value_start(out)) out = out "./"; out = out c }
          continue
        }
        if (c == "$") {
          tail = substr(v, n); parameter = ""; width = 0
          if (substr(tail, 1, 7) == "${HOME}") { parameter = "${HOME}"; width = 7 }
          else if (substr(tail, 1, 5) == "$HOME" && substr(tail, 6, 1) !~ /[A-Za-z0-9_]/) { parameter = "$HOME"; width = 5 }
          if (width) {
            if (!value_start(out)) word_unknown = 1
            if (!home_at) home_at = length(out) + 1
            out = out parameter; n += width - 1; continue
          }
          nextc = substr(v, n + 1, 1)
          # Dollar-quote syntax is literal inside double quotes.
          if (nextc ~ /[A-Za-z0-9_({@*#?$!-]/ || (quote == "" && (nextc == single || nextc == "\""))) word_unknown = 1
        }
        if (quote == "\"") {
          if (c == "\"") { quote = ""; continue }
          if (c == "~" && value_start(out)) out = out "./"
          if (c == "\\" && n < length(v)) {
            nextc = substr(v, n + 1, 1)
            if (nextc == "\\" || nextc == "\"" || nextc == "$" || nextc == "`") {
              if (nextc == "$" && value_start(out)) out = out "./"
              out = out nextc; n++; continue
            }
          }
          out = out c; continue
        }
        if (c == single || c == "\"") { out = literal_tilde(out); quote = c; continue }
        if (c == "\\") {
          if (n == length(v)) return ""
          out = literal_tilde(out); nextc = substr(v, ++n, 1)
          if ((nextc == "~" || nextc == "$") && value_start(out)) out = out "./"
          out = out nextc; continue
        }
        out = out c
      }
      if (quote != "") { word_unknown = 1; return "" }
      if (home_at && substr(out, home_at) !~ /^\$(HOME|\{HOME\})(\/|$)/) word_unknown = 1
      return out
    }
    # Skip the same literal condition, wrapper and assignment forms for both
    # option and environment targets. Values are decoded without deleting data.
    function verb_at(      i, flag, token) {
      i = 1
      while (i <= NF) {
        token = word($i)
        if ($i ~ /^(if|while|until|then|do|else|elif|!)$/ || $i == "{" || $i == "}") { i++; continue }
        if ((token == "op" || token ~ /\/op$/) && i + 2 <= NF && word($(i + 1)) == "run" && word($(i + 2)) == "--") { i += 3; continue }
        if (token ~ /^[A-Za-z_][A-Za-z0-9_]*=/) { i++; continue }
        if (token ~ /^(sudo|doas|command|exec|nohup|nice|ionice|time|timeout|env)$/) {
          if (token == "timeout") { i++; if (i <= NF && word($i) ~ /^[0-9]+(\.[0-9]+)?[smhd]?$/) i++ }
          else i++
          while (i <= NF && word($i) ~ /^-/) {
            flag = word($i); i++
            if (flag !~ /=/ && i <= NF && word($i) !~ /^-/ && word($i) != "git" && word($i) !~ /\/git$/) i++
          }
          continue
        }
        if (token ~ /^-/) { i++; continue }
        break
      }
      return i
    }
    {
      v = verb_at()
      if (v > NF || (word($v) != "git" && word($v) !~ /\/git$/)) next
      if (opt == "GIT_DIR") {
        d = ""
        for (i = 1; i < v; i++) {
          token = word($i)
          if (index(token, "GIT_DIR=") == 1) d = word_unknown ? "" : substr(token, 9)
        }
        if (d != "") found = d
        next
      }
      for (j = v + 1; j <= NF; j++) {
        token = word($j)
        if (index(token, opt "=") == 1) {
          found = word_unknown ? "" : substr(token, length(opt) + 2)
          if (opt != "-C") break
          changes++; continue
        }
        if (token == opt && j < NF) {
          found = word($(j + 1))
          if (word_unknown) found = ""
          if (opt != "-C") break
          changes++; j++; continue
        }
        if (token !~ /^-/) break
        if (token ~ /^-[Cc]$/ && j < NF) { j++; continue }
        if (token ~ /^--(git-dir|work-tree|namespace|exec-path|super-prefix)$/ && j < NF) { j++; continue }
      }
    }
    END { if (found != "" && (opt != "-C" || changes == 1)) print found }'
}

# The repository a git dir belongs to: the directory containing a `.git`, and
# the git dir itself for a bare or separate one, which has no containing work
# tree. See the header on why the containing directory and not the git dir.
llmctx_target_repo_of_git_dir() { # <git dir>
  local d="$1"
  # `/r/.git/./` and `/r/.git` are the same directory, and the first used to
  # answer `/r/.git/.` -- the git dir itself, where `--show-toplevel` is fatal,
  # which is precisely the bypass this function exists to avoid. Trailing
  # slashes and `/.` segments are collapsed until neither is left.
  d="$(llmctx_target_strip_slashes "$d")"
  while [[ "$d" == */. && "$d" != "/." ]]; do
    d="$(llmctx_target_strip_slashes "${d%/.}")"
  done
  [[ "$d" != "/." ]] || d="/"
  case "$d" in
    */.git) printf '%s\n' "${d%/.git}" ;;
    .git) printf '%s\n' "." ;;
    *) printf '%s\n' "$d" ;;
  esac
}

llmctx_target_from_command() {
  local cmd="$1" dir var assigned resolved

  # A heredoc body is data: a note that tells its reader to `cd` somewhere, or
  # quotes `git -C <dir>`, must not choose the directory the command acts on
  # (#181). Every rule below reads the text with the bodies already gone, when
  # the command only writes text; see llmctx_target_without_heredocs.
  cmd="$(llmctx_target_without_heredocs "$cmd" | llmctx_target_join_continued_lines)"

  # `--git-dir` names the repository outright, and outranks everything: it
  # beats the GIT_DIR environment variable (measured: `GIT_DIR=a git
  # --git-dir=b rev-parse` answers for b), and it beats `-C`, which only
  # changes the directory the option is then read relative to.
  dir="$(llmctx_target_git_value "$cmd" "--git-dir")"
  if [[ -n "$dir" ]]; then
    llmctx_target_repo_of_git_dir "$(llmctx_target_expand_home "$dir")"
    return 0
  fi

  # A leading `GIT_DIR=<d> git …` assignment says the same thing one step
  # lower, since the option above wins when both are present. Only an
  # assignment in front of a git VERB counts -- `git commit -m "GIT_DIR=x"`
  # is a message, and `GIT_DIR=x make` is not git's business.
  dir="$(llmctx_target_git_value "$cmd" "GIT_DIR")"
  if [[ -n "$dir" ]]; then
    llmctx_target_repo_of_git_dir "$(llmctx_target_expand_home "$dir")"
    return 0
  fi

  # `git -C <dir> …` states its own target, and outranks any `cd`.
  dir="$(printf '%s' "$cmd" |
    sed -n 's/.*git[[:space:]]\{1,\}-C[[:space:]]\{1,\}\([^[:space:]]\{1,\}\).*/\1/p' | head -1)"
  # Keep the legacy selection for plain -C spellings (including substitutions).
  # Fill its quote/escape gap only with one unambiguous literal -C value.
  case "$dir" in
    "" | *\"* | *\'* | *\\*)
      resolved="$(llmctx_target_git_value "$cmd" "-C")"
      [[ -z "$resolved" ]] || dir="$resolved"
      ;;
  esac
  if [[ -n "$dir" ]]; then
    llmctx_target_expand_home "$dir"
    return 0
  fi

  # Any `cd` that begins a STATEMENT counts, and the LAST one wins.
  #
  # `sed` reads line by line, so `$` is end-of-LINE: a `cd` terminated by a
  # newline in a multi-line script is the same statement as one terminated by
  # `&&`, since the commands after it run in that directory either way.
  # Requiring `&&` rejected the most ordinary shape a multi-line script has.
  #
  # Last-wins replaced a leading-only rule. That rule declined to follow a `cd`
  # behind a prefix on the grounds that half-parsing shell is wrong in both
  # directions — correct as a principle, but leading-only was not the
  # conservative end of it. Measured before the change:
  #
  #   cd <feature> && git commit                        ALLOW   correct
  #   lsof … | xargs kill; cd <feature> && git commit    DENY    false positive
  #   cd <feature> && cd <primary-on-main> && git commit ALLOW   REAL VIOLATION
  #
  # The third is the hole: the second `cd` is the one the shell honours, the
  # commit lands on the trunk, and the guard allowed it — the exact failure the
  # leading-only comment cited as its reason not to widen. Last-wins is what
  # the shell does for sequential statements, so it fixed the false positive
  # and closed the hole together.
  dir="$(llmctx_target_statements "$cmd" |
    sed -E -n "s/^[[:space:]]*cd[[:space:]]+[\"']?([^\"']*[^\"' ])[\"']?[[:space:]]*\$/\1/p" |
    tail -1)"
  [[ -n "$dir" ]] || return 0

  dir="$(llmctx_target_expand_home "$dir")"

  # THE ONE DIVERGENCE, now decided.
  #
  # `cd "$VAR"` where the assignment is not in this command text cannot be
  # resolved here. branch-gate.sh used to keep the literal `$VAR` and let its
  # `-d` test reject it, falling back to the session cwd. account-gate.sh kept
  # the literal too, but had no `-d` test, so it canonicalised `$VAR` — which
  # walks up to the nearest existing ancestor and could select a route the
  # command never named.
  #
  # Returning nothing is the conservative reading of both: an unresolvable
  # variable means "cannot tell", the caller falls back to the cwd it was given,
  # and no route is matched on the strength of a path nobody wrote. That makes
  # account-gate.sh strictly more careful than before and leaves
  # branch-gate.sh's effective behaviour unchanged.
  case "$dir" in
    '$'*)
      # Only the variable NAME is a lookup key, and it is a bare identifier
      # (#136). A trailing /sub stays a subpath and is re-appended after the
      # value is resolved. Interpolating the whole word into the assignment
      # lookup's sed expression let a slash end the substitute command early:
      # sed errored, trap 'exit 0' swallowed it, and the guard failed open.
      if [[ "$dir" =~ ^\$\{([A-Za-z_][A-Za-z0-9_]*)\}(.*)$ ]]; then
        var="${BASH_REMATCH[1]}"
        subpath="${BASH_REMATCH[2]}"
      elif [[ "$dir" =~ ^\$([A-Za-z_][A-Za-z0-9_]*)(.*)$ ]]; then
        var="${BASH_REMATCH[1]}"
        subpath="${BASH_REMATCH[2]}"
      else
        return 0
      fi
      assigned="$(llmctx_target_assigned_value "$cmd" "$var")"
      [[ -n "$assigned" ]] || return 0
      dir="$(llmctx_target_expand_home "$assigned")$subpath"
      ;;
  esac

  printf '%s\n' "$dir"
}

# ---------------------------------------------------------------- push
# WHAT A PUSH NAMES (#484). The branch, Codex and outward gates each read a
# `git push` statement's words with a loop of their own, and the three loops
# disagreed: one counted `--mirror` as pushing every branch and another did
# not, one resolved `heads/main` and another did not, one took `--repo`'s value
# for the remote and another did not. These two functions are the one reading.
# They report what git does with the words, measured with
# `git push --dry-run --porcelain`; each gate decides from that by its own
# policy, so a dry run, a delete or an invalid refspec can still mean different
# things to different gates.

# A redirect word: its operator, then any target written in the same word.
# BASH_REMATCH[3] is that target, empty when the target is the next word.
# shellcheck disable=SC2034 # also read by outward-gate.sh
LLMCTX_REDIRECT_RE='^(&>>?|[0-9]*(<<<|<<-|<<|>>|>&|<&|<>|>|<))(.*)$'

# git push's long options, as `git push -h` lists them for git 2.98.0. All but
# the last four can be negated with `--no-`; `--no-verify` is its own option,
# and so is `--verify`. tests/gate-forms-test.sh checks this list against the
# git it runs with.
LLMCTX_PUSH_LONG_OPTS="all atomic branches delete dry-run exec follow-tags force force-if-includes force-with-lease mirror porcelain progress prune push-option quiet receive-pack recurse-submodules repo set-upstream signed tags thin verbose"
LLMCTX_PUSH_PLAIN_OPTS="ipv4 ipv6 no-verify verify"

# llmctx_target_push_long "<a word that starts with -->"
#
# Prints the option git reads the word as, `--<name>` or `--no-<name>`, with
# any `=value` dropped. Git takes a unique prefix of a long option as that
# option (#545): `--del` is `--delete`, `--no-dr` is `--no-dry-run`. An exact
# name wins over a longer one it is a prefix of. A prefix that matches more
# than one option, such as `--forc` or `--d`, prints nothing; git refuses it,
# so nothing is pushed. A word that is no option prints nothing too.
llmctx_target_push_long() { # <word>
  local w="${1#--}" o hit="" n=0
  w="${w%%=*}"
  [[ -n "$w" ]] || return 0
  for o in $LLMCTX_PUSH_LONG_OPTS $LLMCTX_PUSH_PLAIN_OPTS; do
    if [[ "$w" == "$o" ]]; then
      printf -- '--%s\n' "$o"
      return 0
    fi
  done
  for o in $LLMCTX_PUSH_LONG_OPTS; do
    if [[ "$w" == "no-$o" ]]; then
      printf -- '--no-%s\n' "$o"
      return 0
    fi
  done
  for o in $LLMCTX_PUSH_LONG_OPTS $LLMCTX_PUSH_PLAIN_OPTS; do
    [[ "$o" == "$w"* ]] || continue
    hit="--$o" n=$((n + 1))
  done
  for o in $LLMCTX_PUSH_LONG_OPTS; do
    [[ "no-$o" == "$w"* ]] || continue
    hit="--no-$o" n=$((n + 1))
  done
  [[ "$n" -ne 1 ]] || printf '%s\n' "$hit"
}

# llmctx_target_push_words "<the words after push, quotes removed>"
#
# Sets:
#   LLMCTX_PUSH_REMOTE     the first argument, or empty
#   LLMCTX_PUSH_REFSPECS   an array of the later arguments, as written
#   LLMCTX_PUSH_OPTIONS    an array of the option words, as written; a value
#                          given as the next word is not one of them
#   LLMCTX_PUSH_EVERY      `--all`, `--branches` or `--mirror`, the last one
#                          given, which push every branch; else empty
#   LLMCTX_PUSH_TAGS       1 for `--tags`, which pushes tags and no branch,
#                          unless a later `--no-tags` cancels it
#   LLMCTX_PUSH_DRY        1 for `--dry-run`, or `-n` in a cluster of short
#                          options of letters and digits only, before any
#                          `-o`, unless a later `--no-dry-run` cancels it
#   LLMCTX_PUSH_LONGS      an array of the long options as git reads them,
#                          from llmctx_target_push_long: `--del` is `--delete`.
#                          A prefix git refuses as ambiguous is not in it.
#   LLMCTX_PUSH_SHORTS     the letters of every short-option cluster, up to
#                          any `o`: `-fu` gives `fu`
#
# The words are split as written, never matched against files, so
# `refs/heads/*` stays a refspec. A word that starts with `#` starts a comment
# and ends the reading, even when an option or redirect awaits its value;
# `\#`, which llmctx_target_strip_quotes leaves for a
# `#` the shell does not read as a comment, is the word `#...` (#545). A
# long option is read by its unique prefix, as git reads it (#545). A redirect
# is not an argument: one written apart takes
# the next word as its target, and one attached to a word ends that word, as
# `main>/dev/null` pushes `main`. `-o`, `--push-option`, `--repo`,
# `--receive-pack` and `--exec` take the next word as their value, and so does
# a cluster of short options that ends in `o` (`-uo`); after `--repo <x>` the
# first argument is still the remote, as git reads it. After `--` every word
# is an argument.
# shellcheck disable=SC2034 # the gates that call this read what it sets
llmctx_target_push_words() { # <the words after push>
  local words=() w skip=0 args=0 nargs=0 letters long
  LLMCTX_PUSH_REMOTE=""
  LLMCTX_PUSH_REFSPECS=()
  LLMCTX_PUSH_OPTIONS=()
  LLMCTX_PUSH_EVERY=""
  LLMCTX_PUSH_TAGS=0
  LLMCTX_PUSH_DRY=0
  LLMCTX_PUSH_LONGS=()
  LLMCTX_PUSH_SHORTS=""
  read -r -d '' -a words <<<"$1" || true
  for w in ${words[@]+"${words[@]}"}; do
    [[ "$w" != '#'* ]] || break
    if [[ "$skip" -eq 1 ]]; then
      skip=0
      continue
    fi
    w="${w//\\#/#}"
    if [[ "$w" =~ $LLMCTX_REDIRECT_RE ]]; then
      [[ -n "${BASH_REMATCH[3]}" ]] || skip=1
      continue
    fi
    if [[ "$args" -eq 0 && "$w" == -?* ]]; then
      LLMCTX_PUSH_OPTIONS+=("$w")
      case "$w" in
        --) args=1 ;;
        --*)
          long="$(llmctx_target_push_long "$w")"
          [[ -z "$long" ]] || LLMCTX_PUSH_LONGS+=("$long")
          case "$long" in
            --all | --branches | --mirror) LLMCTX_PUSH_EVERY="$long" ;;
            --tags) LLMCTX_PUSH_TAGS=1 ;;
            --no-tags) LLMCTX_PUSH_TAGS=0 ;;
            --dry-run) LLMCTX_PUSH_DRY=1 ;;
            --no-dry-run) LLMCTX_PUSH_DRY=0 ;;
            --repo | --push-option | --receive-pack | --exec | --recurse-submodules)
              [[ "$w" == *=* ]] || skip=1
              ;;
          esac
          ;;
        *)
          # Short options up to an `o`, whose value is the rest of the word,
          # or the next word when the `o` ends it.
          letters="${w#-}"
          letters="${letters%%o*}"
          LLMCTX_PUSH_SHORTS="$LLMCTX_PUSH_SHORTS$letters"
          # Only a word of letters is known to be what git reads: `-$n` may
          # expand to anything, so it is not read as a dry run.
          [[ "$letters" == *[!a-zA-Z0-9]* || "$letters" != *n* ]] || LLMCTX_PUSH_DRY=1
          [[ "$w" != "-${letters}o" ]] || skip=1
          ;;
      esac
      continue
    fi
    case "$w" in
      *'>'* | *'<'*)
        case "$w" in *'>' | *'<') skip=1 ;; esac
        w="${w%%[<>]*}"
        [[ -n "$w" ]] || continue
        ;;
    esac
    nargs=$((nargs + 1))
    if [[ "$nargs" -eq 1 ]]; then
      LLMCTX_PUSH_REMOTE="$w"
    else
      LLMCTX_PUSH_REFSPECS+=("$w")
    fi
  done
}

# llmctx_target_refspec "<refspec>"
#
# Sets LLMCTX_REF_FORCE (1 for a leading `+`), LLMCTX_REF_SRC and
# LLMCTX_REF_DST, and LLMCTX_REF_KIND, which says what the destination is:
#
#   branch    a branch, named in DST: `main`, `heads/main`, `refs/heads/main`,
#             and in `src:dst` the destination, spelled any of those ways.
#             After a colon, git resolves `heads/main` to `refs/heads/main`
#             only when the remote already has main, and otherwise creates
#             `refs/heads/heads/main`; DST is `main` either way, which errs
#             toward refusing a push to a protected branch. A caller that
#             covers a push must read the destination as written. After a
#             colon `HEAD` is a branch named HEAD, as git creates it.
#   current   `HEAD` or `@` alone: the branch checked out, under its own name
#   glob      a wildcard, in DST as written; git matches it against full ref
#             names, so `*` and `refs/heads/*` reach every branch and
#             `feature/*` reaches none
#   delete    `:dst`, which deletes DST on the remote
#   matching  a bare `:`, which pushes every branch the remote also has
#   other     a ref outside refs/heads/, such as `refs/tags/v1`, in DST
#   invalid   a refspec git refuses: `src:`, `src:@`, a wildcard on one side
#   unread    one holding `$` or a backquote, which this does not resolve; the
#             refspec is in SRC
#
# SRC is the source with `refs/heads/` or `heads/` removed, `HEAD` for `HEAD`
# or `@`, and a wildcard as written; it is empty for a delete or matching push.
# shellcheck disable=SC2034 # the gates that call this read what it sets
llmctx_target_refspec() { # <refspec>
  local s="$1" src dst wild_src=0 wild_dst=0
  LLMCTX_REF_FORCE=0
  LLMCTX_REF_SRC=""
  LLMCTX_REF_DST=""
  LLMCTX_REF_KIND=""
  if [[ "$s" == +* ]]; then
    LLMCTX_REF_FORCE=1
    s="${s#+}"
  fi
  case "$s" in
    *'$'* | *'`'*)
      LLMCTX_REF_KIND=unread
      LLMCTX_REF_SRC="$s"
      return 0
      ;;
  esac
  if [[ "$s" != *:* ]]; then
    case "$s" in
      HEAD | @)
        LLMCTX_REF_KIND=current
        LLMCTX_REF_SRC=HEAD
        return 0
        ;;
    esac
    src="$s" dst="$s"
  else
    src="${s%%:*}" dst="${s#*:}"
  fi
  case "$src" in
    *"*"*) LLMCTX_REF_SRC="$src" ;; # a wildcard is matched as written
    HEAD | @) LLMCTX_REF_SRC=HEAD ;;
    refs/heads/*) LLMCTX_REF_SRC="${src#refs/heads/}" ;;
    heads/*) LLMCTX_REF_SRC="${src#heads/}" ;;
    *) LLMCTX_REF_SRC="$src" ;;
  esac
  if [[ -z "$src" && -z "$dst" ]]; then
    LLMCTX_REF_KIND=matching
    return 0
  fi
  # A wildcard must be on both sides or neither; a delete has no source side.
  [[ "$src" != *'*'* ]] || wild_src=1
  [[ "$dst" != *'*'* ]] || wild_dst=1
  if [[ -z "$dst" || "$dst" == @ ]] || [[ -n "$src" && "$wild_src" -ne "$wild_dst" ]]; then
    LLMCTX_REF_KIND=invalid
    return 0
  fi
  if [[ "$dst" == *'*'* ]]; then
    LLMCTX_REF_KIND=glob
    LLMCTX_REF_DST="$dst"
    return 0
  fi
  case "$dst" in
    refs/heads/*) LLMCTX_REF_DST="${dst#refs/heads/}" ;;
    heads/*) LLMCTX_REF_DST="${dst#heads/}" ;;
    refs/*)
      LLMCTX_REF_KIND=other
      LLMCTX_REF_DST="$dst"
      return 0
      ;;
    *) LLMCTX_REF_DST="$dst" ;;
  esac
  if [[ -z "$src" ]]; then
    LLMCTX_REF_KIND=delete
  else
    LLMCTX_REF_KIND=branch
  fi
}

# ---------------------------------------------------------------- WHICH TOOL
#
# Another runner can run these gates with its own tool names (#698). Grok runs
# them through its Claude compatibility: it maps Claude's names when it
# matches a hook (`Bash` matches `run_terminal_command`), and sends its own in
# the input. A gate that judged only Claude's names saw a call it did not
# recognise and allowed it, so an edit on main landed and a push ran.
#
# llmctx_target_tool sets LLMCTX_TOOL to the Claude Code name the tool stands
# for (Bash, Edit, Write, NotebookEdit, MultiEdit); to `other` for a Claude
# Code tool no gate judges, or no name at all; and to `unknown` for anything
# else. A gate asks on `unknown`, naming the tool: it cannot tell what the call
# changes, and a prompt shows a rename where an allow hides it (owner's
# decision on #698). Under Claude Code the shipped matchers never pass a gate
# an `unknown` name; a matcher widened to a Claude tool missing from the
# `other` list would make that tool ask, which is a prompt, not a block.
#
# Grok's names: search_replace and run_terminal_command were captured from a
# live Grok Build 1.0.122 run; hashline_edit, and Shell, StrReplace and
# EditNotebook under its Cursor preset, come from the guide Grok ships
# (10-hooks.md, "Tool Name Aliases"). The gates read a call's path from
# tool_input.file_path, then notebook_path (Claude Code's NotebookEdit, #727),
# then path and target_notebook (that preset's fields).
# tests/runner-tool-names-test.sh holds the cases.
# shellcheck disable=SC2034 # the gates that call this read what it sets
llmctx_target_tool() { # <tool_name>
  case "$1" in
    Bash | Edit | Write | NotebookEdit | MultiEdit) LLMCTX_TOOL="$1" ;;
    run_terminal_command | Shell) LLMCTX_TOOL=Bash ;;
    search_replace | hashline_edit | StrReplace) LLMCTX_TOOL=Edit ;;
    EditNotebook) LLMCTX_TOOL=NotebookEdit ;;
    "" | Read | Glob | Grep | LS | NotebookRead | WebFetch | WebSearch | Task | Agent | \
      TodoWrite | Skill | ToolSearch | mcp__*) LLMCTX_TOOL=other ;;
    *) LLMCTX_TOOL=unknown ;;
  esac
}

# llmctx_target_read_tool sets LLMCTX_READ_TOOL to the Claude Code read tool a
# name stands for (Read, Grep or Glob), or to nothing. Only account-gate.sh
# calls it, because only that gate judges reads (#791). llmctx_target_tool
# still calls these names `other`, so the branch, irreversible and outward
# gates see them exactly as before.
#
# Grok's names come from the guide Grok 1.0.122 ships (10-hooks.md, "Tool Name
# Aliases"): read_file for Read, grep for Grep, and list_dir, with its client
# name List, for Glob and LS. Grok maps a Read, Grep or Glob matcher onto them,
# so a gate that called them `unknown` would ask before every read. No live
# run has captured them or their input fields.
# shellcheck disable=SC2034 # account-gate.sh reads what it sets
llmctx_target_read_tool() { # <tool_name>
  case "$1" in
    Read | Grep | Glob) LLMCTX_READ_TOOL="$1" ;;
    read_file) LLMCTX_READ_TOOL=Read ;;
    grep) LLMCTX_READ_TOOL=Grep ;;
    list_dir | List) LLMCTX_READ_TOOL=Glob ;;
    *) LLMCTX_READ_TOOL="" ;;
  esac
}

# The directory a glob pattern starts from: everything before the first path
# component holding a glob character, without its trailing slash, or nothing
# when the first component already holds one. `/a/b/**/*.py` gives `/a/b`,
# `../x/*.md` gives `../x`, and `*.py` gives nothing.
llmctx_target_glob_base() { # <pattern>
  local literal="${1%%[*?[{]*}"
  [[ "$literal" == "$1" ]] && literal="$(dirname -- "$1")/"
  [[ "$literal" == */* ]] || return 0
  literal="${literal%/*}"
  printf '%s\n' "${literal:-/}"
}

# Whether the part of a pattern after its leading directory can leave that
# directory: a `..` component, or braces holding a slash, such as
# `*/../../x/**` or `{../x,y}/**`. The base then does not say where the pattern
# searches. Braces listing file endings, as in `**/*.{ts,tsx}`, stay inside.
llmctx_target_glob_wanders() { # <pattern>
  local base rest="$1"
  base="$(llmctx_target_glob_base "$1")"
  [[ -n "$base" ]] && rest="${1#"$base"}"
  [[ "/$rest/" == */../* ]] && return 0
  [[ "$rest" =~ \{[^}]*/ ]]
}

# The reason a gate gives when it asks on an unknown tool, set in
# LLMCTX_TOOL_REASON.
# shellcheck disable=SC2034 # the gates that call this read what it sets
llmctx_target_unknown_tool_reason() { # <gate> <tool_name>
  LLMCTX_TOOL_REASON="$1 does not know the tool \`$2\`, so it cannot tell what this call changes, and asks rather than let it through unjudged.

If the call is what you meant, approve it. If a runner renamed one of its tools, add the name to llmctx_target_tool in bin/lib/target.sh."
}
