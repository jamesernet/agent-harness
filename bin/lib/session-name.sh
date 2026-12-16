# shellcheck shell=bash
# Session names (#312, #319), and where a session leaves a renaming request for
# its own UserPromptSubmit hook (#333). Sourced by worktree.sh and
# session-title.sh, and installed beside the session-title hook, which cannot
# reach either.

# The scope every session name in a repository starts with: the local
# llmctx.sessionCode, else the main checkout's directory name, letters and
# digits only. Empty when neither leaves anything.
llmctx_session_scope() { # llmctx_session_scope <main checkout>
  local code
  code="$(git -C "$1" config --local --get llmctx.sessionCode || true)"
  [[ -n "$code" ]] || code="$(basename "$1")"
  printf '%s' "$code" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cd 'a-z0-9'
}

llmctx_session_name() { # llmctx_session_name <main checkout> <branch> [<unit>]
  local code leaf name unit="${3:-}"
  code="$(llmctx_session_scope "$1")"
  leaf="$(printf '%s' "${2#*/}" | LC_ALL=C tr '[:upper:]' '[:lower:]' |
    LC_ALL=C sed -e 's/[^a-z0-9][^a-z0-9]*/-/g' -e 's/^-//' -e 's/-$//')"
  if [[ -z "$code" ]]; then
    echo "worktree.sh session-name: llmctx.sessionCode or the directory name leaves no scope; set one: git config llmctx.sessionCode <code>" >&2
    return 1
  fi
  if [[ -z "$leaf" ]]; then
    echo "worktree.sh session-name: \"$2\" leaves nothing to name a session after" >&2
    return 1
  fi
  if [[ -n "$unit" ]]; then
    case "$leaf" in
      *[!0-9]*) [[ "${leaf%%-*}" == *[!0-9]* ]] || leaf="${leaf#*-}" ;;
      *) leaf="" ;;
    esac
    leaf="$unit${leaf:+-$leaf}"
  fi
  name="$code-$leaf"
  while [[ "${#name}" -gt 32 && "$leaf" == *-*-* ]]; do
    leaf="${leaf%-*}"
    name="$code-$leaf"
  done
  echo "$name"
}

# A request is one file per session, named by its Claude Code session id and
# holding the name; the hook uses it up on the next prompt.
llmctx_session_title_dir() {
  printf '%s/agent-harness/session-titles\n' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

# A name msg can address, and a session id safe to use as a file name.
llmctx_session_valid_name() { [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]]; }
llmctx_session_valid_id() { [[ "$1" =~ ^[A-Za-z0-9-]+$ ]]; }
