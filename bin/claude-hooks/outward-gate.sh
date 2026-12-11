#!/usr/bin/env bash
set -euo pipefail

# Claude Code PreToolUse hook: an action that leaves the machine needs a grant.
#
# "Never push or open a PR without being asked" was a sentence in the
# guidelines with nothing behind it. ADR-004 (#89) gives it a mechanism: the
# owner's yes is written into the branch's own git config as a grant, and this
# gate asks before any `git push` no grant covers.
#
#   branch.<branch>.llmctxGrant   multi-valued, read from --local config only
#
#     push       push this branch to its own ref, never forced
#
# THIRD TENANT ON THE LADDER. `outwardPolicy` resolves like `irreversiblePolicy`
# (repo-local git config, committed .llmctx.json, global git config, built-in
# `ask`), and `llmctx explain outwardPolicy` reports which tier answered. An
# action a grant covers runs silently. One that no grant covers gets the
# policy: `ask`, `deny`, or nothing under `off`. `remind` is treated as `ask`.
#
# WHAT A GRANT COVERS, exactly, because everything else asks:
#
#   git push   with `push`: the refspecs name only this branch's own ref
#              (<branch>, HEAD, refs/heads/<branch>, or one of those onto
#              <branch>), and the only flags are -u, -v, -q, -n and their long
#              forms, --progress and --porcelain. With no refspec, git config
#              decides where the push goes, so it is covered only where
#              push.default is unset, `simple`, `current` or `nothing` and no
#              remote carries a push refspec or `mirror`. A forced push is never
#              covered; irreversible-gate.sh has its own opinion of that one.
#
# The branch is the one checked out where the STATEMENT runs: its own
# `git -C`, `--git-dir` or `GIT_DIR=`, else the last `cd` in front of it in the
# same shell, else the session's directory. bin/lib/target.sh resolves each of
# those; it is asked per statement, so another statement's `-C`, a later `cd`
# and a `cd` inside a subshell do not lend their branch's grant.
#
# FAILS SAFE, the opposite of the other gates. On a command that may be a
# covered one, anything this cannot read is "not covered by a grant" and gets
# the policy: an unparsed refspec, an argument held in a variable, a flag it
# does not know, a directory it cannot resolve, a config file git cannot parse,
# a grant value outside the vocabulary. Where it cannot even resolve the policy
# -- jq or a library missing, an error of its own -- it asks. On every other
# command it prints nothing and costs one jq.
#
# HOW A COMMAND IS READ. Twice, and the two readings must agree:
#
#   * bin/lib/target.sh's statement splitter, the one irreversible-gate.sh
#     uses. It knows nothing about quotes, so it cannot be talked out of seeing
#     a statement by one.
#   * a reader of this hook's own that does know quotes, so that
#     `--body "a; b" 12` is one statement with its arguments in the right
#     places. Quoted text becomes one opaque word, a line continuation is
#     joined, a comment is dropped, and a command inside `$( )` or backticks
#     is a statement of its own.
#
# A covered verb the first reading sees and the second does not means quoted
# text reads as a command, or the second reader lost its place. Either way the
# gate cannot tell, and that is "not covered". The cost is a false ask on text
# such as `-m "see (git push origin main)"`; a heredoc body in one of the
# shapes target.sh lists is dropped before either reading and does not ask.
#
# The verb is matched behind the prefixes a shell allows (`sudo`, `env K=V`,
# `K=V`, `command`, `timeout 5`, a leading path), behind `if`/`while`/`until`,
# with git's global options before the subcommand, in any letter case, with
# quotes or backslashes inside the word, across a continued line, and as any
# statement of a list, a subshell, a brace group or a substitution.
#
# WHAT IT DOES NOT CLAIM TO CATCH:
#
#   * A command string handed to another interpreter (`eval`, `bash -c`,
#     `sh -c`, `xargs`, a script, an alias, a shell function defined elsewhere),
#     and a verb or subcommand held in a variable (`$g push`). Judging those
#     means evaluating shell, which this never does.
#   * Which remote a push goes to. `push` covers this branch's own ref on any
#     remote, and nothing here gates `git remote add` or a `pushurl`.
#   * Config that makes a push carry more than the branch, such as
#     `push.followTags`.
#   * A `cd` that only a shell could follow: `cd -`, `pushd`, a relative `cd`
#     after another `cd`. Those are "cannot resolve the directory", so a covered
#     command behind one asks; they are listed because the answer is an ask,
#     not a judgement.
trap 'finish' EXIT

# Set once the payload is known to mention something this gate may cover, and
# cleared by nothing. From then on every way out of this script either records
# a verdict or asks.
candidate=0
settled=0
finish() {
  if [[ "$candidate" -eq 1 && "$settled" -eq 0 ]]; then
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"outward-gate.sh could not judge a command that may push or write to GitHub (jq or one of its libraries is missing, or it hit an error of its own), so it asks. Approve it if this is what you meant."}}'
  fi
  exit 0
}
silent() {
  settled=1
  exit 0
}

# Could this text spell a covered command at all? Loose on purpose: it only
# decides whether the rest of this script runs. Letters may be separated by the
# quotes, backslashes and line continuations a shell would remove, and the verb
# may be in any case. No pattern substitution: bash 3.2 takes minutes to run one
# over a large command.
nl=$'\n'
j='[\"'"'$nl"']*'
mention_re="p${j}u${j}s${j}h|(^|[^[:alnum:]_.-]|\\\\[ntr])${j}g${j}h${j}([^[:alnum:]_-]|\$)"
mentions() { # <text>
  local hit=1
  shopt -s nocasematch
  if [[ "$1" =~ $mention_re ]]; then hit=0; fi
  shopt -u nocasematch
  return "$hit"
}

input="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  if mentions "$input"; then candidate=1; fi
  exit 0
fi

# One jq for the whole payload: this runs before every Bash call.
tool="" cwd="" cmd=""
if ! {
  IFS= read -r -d '' tool && IFS= read -r -d '' cwd && IFS= read -r -d '' cmd
} < <(jq -j '[.tool_name, .cwd, .tool_input.command]
    | map(if type == "string" then gsub("\u0000"; "") else "" end)
    | join("\u0000") + "\u0000"' 2>/dev/null <<<"$input"); then
  # Not a payload jq can read. It is not a tool call either, but if it names a
  # covered command the safe answer is still to ask.
  if mentions "$input"; then candidate=1; fi
  exit 0
fi
[[ -n "$cwd" ]] || cwd="."

# Only Bash. The matcher in claude/settings.json is re-checked here rather than
# trusted, as in the other gates.
[[ "$tool" == "Bash" && -n "$cmd" ]] || exit 0
mentions "$cmd" || exit 0
candidate=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POLICY_LIB="$SCRIPT_DIR/llmctx-policy.sh"
[[ -f "$POLICY_LIB" ]] || POLICY_LIB="$SCRIPT_DIR/../lib/policy.sh"
[[ -f "$POLICY_LIB" ]] || exit 0
# shellcheck source=../lib/policy.sh
source "$POLICY_LIB"

TARGET_LIB="$SCRIPT_DIR/llmctx-target.sh"
[[ -f "$TARGET_LIB" ]] || TARGET_LIB="$SCRIPT_DIR/../lib/target.sh"
[[ -f "$TARGET_LIB" ]] || exit 0
# shellcheck source=../lib/target.sh
source "$TARGET_LIB"

# ---------------------------------------------------------------- reading

# The reader that knows quotes. One statement per line: `<group>\t<flag>\t<text>`.
#
#   group  which shell the statement runs in: `0` at the top, `0.3` inside the
#          third `( )`, `$( )` or backtick pair opened. A `cd` moves a statement
#          only when its group is the statement's own or one enclosing it.
#   flag   `u` when the statement holds an unquoted `$` expansion or
#          substitution, whose result the shell splits into words; else `-`.
#   text   the words, single-spaced, quotes removed. Inside quotes a character
#          that is not plain ([A-Za-z0-9_./:=@+,%^~-] and `$`) becomes `?`, so a
#          quoted string is one word and a `?` always means "quoted, opaque".
#          An unquoted `?` is written `*`: both are globs.
#
# `st` is the stack of what encloses the current character: s '…', e $'…',
# d "…", and three that hold statements of their own -- P `$( )` or `<( )`,
# B backticks, G a plain `( )`. A last line `!` means the text ended inside one
# of them: the reader lost its place, and the caller treats that as unreadable.
# shellcheck disable=SC2016  # an awk program, not a shell string
READER='
function top() { return st == "" ? "" : substr(st, length(st), 1) }
function push(c) { st = st c; mark[length(st)] = length(buf[lvl]) }
function pop() { st = substr(st, 1, length(st) - 1) }
function add(c) { buf[lvl] = buf[lvl] c }
function last() { return buf[lvl] == "" ? " " : substr(buf[lvl], length(buf[lvl]), 1) }
function q(c) { return c ~ /[A-Za-z0-9_.\/:=@+,%^~$-]/ ? c : "?" }
function enter() { lvl++; buf[lvl] = ""; unq[lvl] = 0; grp[lvl] = grp[lvl - 1] "." (++groups) }
# An empty quoted string is still a word.
function unquote() { if (length(buf[lvl]) == mark[length(st)]) add("?"); pop() }
function flush(    s) {
  s = buf[lvl]; buf[lvl] = ""
  while (sub(/^[ \t]*([{}]|(then|do|else|elif|!)([ \t]+|$))/, "", s)) { }
  gsub(/^[ \t]+|[ \t]+$/, "", s)
  if (s != "") print grp[lvl] "\t" (unq[lvl] ? "u" : "-") "\t" s
  unq[lvl] = 0
}
{ text = text (NR > 1 ? "\n" : "") $0 }
END {
  sq = "\047"; lvl = 0; grp[0] = "0"; buf[0] = ""; unq[0] = 0; n = length(text)
  for (i = 1; i <= n; i++) {
    c = substr(text, i, 1); nx = substr(text, i + 1, 1); x = top()
    if (x == "s") { if (c == sq) unquote(); else add(q(c)); continue }
    if (x == "e") {
      if (c == "\\") { add("?"); i++ } else if (c == sq) unquote(); else add(q(c))
      continue
    }
    if (x == "d") {
      if (c == "\\") { if (nx != "\n") add("?"); i++ }
      else if (c == "\"") unquote()
      else if (c == "$" && nx == "(") { add("?"); push("P"); enter(); i++ }
      else if (c == "`") { add("?"); push("B"); enter() }
      else add(q(c))
      continue
    }
    if (c == "\\") { if (nx != "\n") add(q(nx)); i++ }
    else if (c == sq) push("s")
    else if (c == "\"") push("d")
    else if (c == "$" && nx == sq) { push("e"); i++ }
    else if (c == "$" && nx == "(") { add("$"); unq[lvl] = 1; push("P"); enter(); i++ }
    else if (c == "`") {
      if (x == "B") { flush(); lvl--; pop() }
      else { add("$"); unq[lvl] = 1; push("B"); enter() }
    }
    else if (c == "(") {
      if (last() == "<" || last() == ">") { add("$"); unq[lvl] = 1; push("P"); enter() }
      else { flush(); push("G"); enter() }
    }
    else if (c == ")") { flush(); if (x == "P" || x == "G") { lvl--; pop() } }
    else if (c == "\n" || c == ";" || c == "|") flush()
    else if (c == "&") { if (last() == ">" || last() == "<" || nx == ">") add("&"); else flush() }
    else if (c == "#" && last() == " ") { while (i < n && substr(text, i + 1, 1) != "\n") i++ }
    else if (c == " " || c == "\t") { if (last() != " ") add(" ") }
    else if (c == "$") { add("$"); unq[lvl] = 1 }
    else if (c == "?") add("*")
    else add(c)
  }
  lost = st != ""
  while (lvl >= 0) { flush(); lvl-- }
  if (lost) print "!"
}'

# What a shell allows in front of a verb, from the library the other gates use,
# plus the three keywords whose condition is itself a command. The verb is
# matched in any case: on a case-insensitive filesystem `GIT` runs git.
verb_re="^[[:space:]]*((if|while|until)[[:space:]]+)*${LLMCTX_CMD_PREFIX_RE}([^[:space:]]*/)?"
git_re="${verb_re}[Gg][Ii][Tt][[:space:]]+"
push_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}push([[:space:]]|\$)"
# The global options a push may sit behind and still be read: the ones that say
# where, and the pager. `-c <k>=<v>` is not one, because it can change what a
# bare push pushes.
push_strict_re="${git_re}(-C[[:space:]]+[^[:space:]]+[[:space:]]+|--(git-dir|work-tree)(=|[[:space:]]+)[^[:space:]]+[[:space:]]+|--no-pager[[:space:]]+|-[pP][[:space:]]+)*push([[:space:]]|\$)"

# Which covered command a statement is, by its verb alone. Used on both
# readings, so it must not depend on arguments being in the right places.
# Sets SIG (empty: not covered).
sig_of() { # <statement>
  SIG=""
  if [[ "$1" =~ $push_re ]]; then SIG="push"; fi
}

# A word with nothing in it the gate has to guess at.
is_literal() { [[ "$1" =~ ^[A-Za-z0-9_./:=@+,%^~-]+$ ]]; }

# `2>&1`, `>/dev/null`, `<<EOF`: sets REDIRECT_TARGET to what follows the
# operator inside the same word, empty when the target is the next word.
redirect_re='^(&>>?|[0-9]*(<<<|<<-|<<|>>|>&|<&|<>|>|<))(.*)$'
is_redirect() { # <word>
  [[ "$1" =~ $redirect_re ]] || return 1
  REDIRECT_TARGET="${BASH_REMATCH[3]}"
}

# ---------------------------------------------------------------- where

# The directory statement <n> of the quote-aware reading runs in. Sets DIR, or
# leaves it empty when the gate cannot tell.
#
# lib/target.sh answers for one command text and takes the first `git -C`
# anywhere in it, then the last `cd`. Asked about the whole command it would
# let `git -C <granted repo> status && git push` push from the session's
# directory on the other repository's grant. So it is asked about the statement
# alone, and then about only the `cd`s and assignments that reach it.
dir_of() { # <n>
  local n="$1" k own reach="" first cds=0 unknown=0 d
  DIR=""
  own="$(llmctx_target_from_command "${b_text[n]}")"
  if [[ -n "$own" ]]; then
    d="$own"
  else
    for ((k = 0; k < n; k++)); do
      case "${b_group[n]}" in "${b_group[k]}" | "${b_group[k]}".*) ;; *) continue ;; esac
      first="${b_text[k]%% *}"
      case "$first" in
        cd)
          cds=$((cds + 1))
          [[ "${b_text[k]}" != "cd" ]] || unknown=1 # a bare `cd` goes home
          reach="$reach${b_text[k]}$nl"
          ;;
        pushd | popd) unknown=1 ;;
        *=*) [[ "${b_text[k]}" == *" "* ]] || reach="$reach${b_text[k]}$nl" ;;
      esac
    done
    d=""
    if [[ "$cds" -gt 0 ]]; then
      d="$(llmctx_target_from_command "$reach")"
      [[ -n "$d" ]] || unknown=1
      # A relative `cd` after another `cd` is relative to the first.
      [[ "$cds" -eq 1 || "$d" == /* ]] || unknown=1
    fi
    [[ "$unknown" -eq 0 ]] || return 0
    [[ -n "$d" ]] || d="$cwd"
  fi
  [[ "$d" == /* ]] || d="$cwd/$d"
  [[ -d "$d" ]] || return 0
  DIR="$d"
}

# The repository, branch and grants for a directory. BRANCH is empty on a
# detached HEAD, on an unborn branch and outside a repository; GRANTS is empty
# unless every value read is one of the vocabulary's.
grant_re='^(push|pr:new|(pr|issue|merge):[1-9][0-9]*)$'
load_dir() { # <dir>
  local values v
  ROOT="" BRANCH="" GRANTS="" GRANT_NOTE=""
  ROOT="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || ROOT=""
  BRANCH="$(git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null)" || BRANCH=""
  [[ "$BRANCH" != "HEAD" ]] || BRANCH=""
  [[ -n "$BRANCH" ]] || return 0
  # --local, and no includes: a grant in global or included config is ignored.
  values="$(git -C "$1" config --local --no-includes --get-all "branch.$BRANCH.llmctxGrant" 2>/dev/null)" || return 0
  while IFS= read -r v; do
    if ! [[ "$v" =~ $grant_re ]]; then
      GRANT_NOTE="branch.$BRANCH.llmctxGrant holds \"$v\", which is not a grant, so none of its values are trusted"
      return 0
    fi
  done <<<"$values"
  GRANTS="$values"
}
has_grant() { # <value>
  [[ "$nl$GRANTS$nl" == *"$nl$1$nl"* ]]
}

# ---------------------------------------------------------------- judging

# Each judge sets WHY: empty when a grant covers the statement, else the
# reason it is not covered.

# Is this refspec the branch's own ref and nothing else?
own_ref() { # <refspec>
  local src="$1" dst=""
  case "$1" in
    *:*)
      src="${1%%:*}"
      dst="${1#*:}"
      case "$dst" in "$BRANCH" | "refs/heads/$BRANCH") ;; *) return 1 ;; esac
      ;;
  esac
  case "$src" in "$BRANCH" | HEAD | "refs/heads/$BRANCH") ;; *) return 1 ;; esac
}

judge_push() { # <statement> <flag>
  local st="$1" words=() n i=0 w remote="" refs=0 value rc
  WHY=""
  if [[ "$2" == "u" ]]; then
    WHY="an unquoted expansion decides its arguments"
    return 0
  fi
  if ! [[ "$st" =~ $push_strict_re ]]; then
    WHY="it has a git option in front of push that can change what is pushed"
    return 0
  fi
  if [[ "$cmd" == *GIT_CONFIG* ]]; then
    WHY="GIT_CONFIG_* in the command can change what is pushed"
    return 0
  fi
  if [[ -z "$BRANCH" ]]; then
    WHY="no branch is checked out there, so no grant can cover it"
    return 0
  fi
  read -r -a words <<<"${st:${#BASH_REMATCH[0]}}"
  n=${#words[@]}
  while ((i < n)); do
    w="${words[i]}"
    i=$((i + 1))
    if is_redirect "$w"; then
      [[ -n "$REDIRECT_TARGET" ]] || i=$((i + 1))
      continue
    fi
    case "$w" in
      --set-upstream | --verbose | --quiet | --progress | --no-progress | --porcelain | --dry-run) ;;
      -[!-]*)
        if ! [[ "$w" =~ ^-[uvqn]+$ ]]; then
          WHY="the grant \`push\` does not cover the flag $w"
          return 0
        fi
        ;;
      -?*)
        WHY="the grant \`push\` does not cover the flag $w"
        return 0
        ;;
      *)
        if ! is_literal "$w"; then
          WHY="the gate cannot read the argument $w"
          return 0
        fi
        if [[ -z "$remote" ]]; then
          remote="$w"
        elif own_ref "$w"; then
          refs=$((refs + 1))
        else
          WHY="$w is not this branch's own ref"
          return 0
        fi
        ;;
    esac
  done
  if [[ "$refs" -eq 0 ]]; then
    # No refspec: git config decides what is pushed. git config exits 1 when
    # the key is not set and higher when it could not read the config at all.
    value="$(git -C "$DIR" config --get push.default 2>/dev/null)" && rc=0 || rc=$?
    case "$rc:$value" in
      1:* | 0:simple | 0:current | 0:nothing) ;;
      0:*)
        WHY="push.default=$value can push a ref other than this branch's own; name the branch"
        return 0
        ;;
      *)
        WHY="git config could not be read there"
        return 0
        ;;
    esac
    git -C "$DIR" config --get-regexp '^remote\..*\.(push|mirror)$' >/dev/null 2>&1 && rc=0 || rc=$?
    case "$rc" in
      1) ;;
      0)
        WHY="a remote there has a push refspec or mirror set, so a push with no refspec can push other refs; name the branch"
        return 0
        ;;
      *)
        WHY="git config could not be read there"
        return 0
        ;;
    esac
  fi
  if ! has_grant push; then
    NEED="push"
    WHY="it needs the grant \`push\`"
  fi
}

# ---------------------------------------------------------------- main

# Both readings. A statement of the first has its quotes and backslashes
# removed for matching, as irreversible-gate.sh does.
a_sigs=()
while IFS= read -r line; do
  sig_of "$line"
  [[ -z "$SIG" ]] || a_sigs+=("$SIG")
done < <(llmctx_target_action_statements "$cmd" | tr -d '\\"'"'")

b_group=() b_flag=() b_text=() b_sig=()
lost=0 covered=0
while IFS=$'\t' read -r group flag text; do
  if [[ "$group" == "!" ]]; then
    lost=1
    continue
  fi
  sig_of "$text"
  [[ -z "$SIG" ]] || covered=$((covered + 1))
  b_group+=("$group")
  b_flag+=("$flag")
  b_text+=("$text")
  b_sig+=("$SIG")
done < <(llmctx_target_without_heredocs "$cmd" | awk "$READER")

[[ "${#a_sigs[@]}" -gt 0 || "$covered" -gt 0 ]] || silent

# Every covered verb the quote-blind reading saw must be one the quote-aware
# reading saw too.
unmatched=""
pool=()
for ((k = 0; k < ${#b_sig[@]}; k++)); do pool+=("${b_sig[k]}"); done
for ((a = 0; a < ${#a_sigs[@]}; a++)); do
  found=0
  for ((k = 0; k < ${#pool[@]}; k++)); do
    if [[ "${pool[k]}" == "${a_sigs[a]}" ]]; then
      pool[k]=""
      found=1
      break
    fi
  done
  [[ "$found" -eq 1 ]] || unmatched="${a_sigs[a]}"
done

# Findings: what is not covered, and where its policy is read from.
f_dir=() f_why=()
note() { # <dir> <why>
  f_dir+=("$1")
  f_why+=("$2")
}
grant_hint=""

if [[ "$lost" -eq 1 || -n "$unmatched" ]]; then
  whole="$(llmctx_target_from_command "$cmd")"
  case "$whole" in "" | /*) ;; *) whole="$cwd/$whole" ;; esac
  [[ -n "$whole" && -d "$whole" ]] || whole="$cwd"
  if [[ "$lost" -eq 1 ]]; then
    note "$whole" "the gate could not read this command to its end (an unclosed quote or bracket), and it may push or write to GitHub"
  else
    note "$whole" "quoted text in this command reads as a command of its own (${unmatched}), and the gate cannot tell the two apart. Passing that text through a heredoc or a file avoids this"
  fi
fi

for ((k = 0; k < ${#b_sig[@]}; k++)); do
  [[ -n "${b_sig[k]}" ]] || continue
  text="${b_text[k]}"
  label="$text"
  [[ "${#label}" -le 100 ]] || label="${label:0:100}..."
  dir_of "$k"
  if [[ -z "$DIR" ]]; then
    note "$cwd" "\`$label\`: the gate cannot tell which directory it runs in"
    continue
  fi
  load_dir "$DIR"
  NEED=""
  case "${b_sig[k]}" in
    push) judge_push "$text" "${b_flag[k]}" ;;
  esac
  [[ -n "$WHY" ]] || continue
  [[ -z "$GRANT_NOTE" ]] || WHY="$WHY ($GRANT_NOTE)"
  note "$DIR" "\`$label\`: $WHY"
  if [[ -n "$NEED" && -n "$BRANCH" && -n "$ROOT" && -z "$GRANT_NOTE" ]]; then
    grant_hint="$grant_hint
  git -C \"$ROOT\" config --add \"branch.$BRANCH.llmctxGrant\" $NEED"
  fi
done

[[ "${#f_why[@]}" -gt 0 ]] || silent

# The policy, for each finding's own repository. An unreadable or invalid
# policy asks; only an explicit `off` is silent.
decision="" reasons="" policies=""
for ((k = 0; k < ${#f_why[@]}; k++)); do
  root="$(git -C "${f_dir[k]}" rev-parse --show-toplevel 2>/dev/null)" || root="${f_dir[k]}"
  want="ask"
  if llmctx_policy_resolve_outward "$root" >/dev/null 2>&1; then
    line="outwardPolicy = $LLMCTX_OUTWARD_POLICY (source: $LLMCTX_OUTWARD_POLICY_SOURCE) in $root"
    case "$LLMCTX_OUTWARD_POLICY" in
      off) continue ;;
      deny) want="deny" ;;
    esac
  else
    line="outwardPolicy could not be resolved in $root, so this asks: $LLMCTX_POLICY_ERROR"
  fi
  [[ "$decision" == "deny" ]] || decision="$want"
  reasons="$reasons
  ${f_why[k]}"
  [[ "$nl$policies$nl" == *"$nl$line$nl"* ]] || policies="$policies$nl$line"
done
[[ -n "$decision" ]] || silent

reason="An outward action that no grant on the branch covers:
$reasons
$policies"
if [[ -n "$grant_hint" ]]; then
  reason="$reason

A grant is the owner's yes for one branch. Writing one asks, and that prompt is the approval:$grant_hint"
fi
reason="$reason

If this is what you meant, approve it. To change the policy here:  git config llmctx.outwardPolicy off|ask|deny"

jq -nc --arg r "$reason" --arg d "$decision" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
settled=1
