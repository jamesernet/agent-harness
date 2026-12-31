#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="$SRC/bin/claude-hooks/account-gate.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-account-gate.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
mkdir -p "$HOME/.claude" "$HOME/.claude-acme" "$HOME/repos/acme/app" "$HOME/repos/acme/mine" "$HOME/repos/personal"
unset CLAUDE_CONFIG_DIR

fail() {
  echo "account gate test failed: $*" >&2
  exit 1
}

payload() { # tool file cwd
  jq -cn --arg t "$1" --arg f "$2" --arg c "$3" \
    '{tool_name:$t, session_id:"test", cwd:$c} + (if $f == "" then {} else {tool_input:{file_path:$f}} end)'
}
run() { # payload [CLAUDE_CONFIG_DIR]
  if [[ -n "${2:-}" ]]; then
    CLAUDE_CONFIG_DIR="$2" bash "$HOOK" <<<"$1"
  else
    bash "$HOOK" <<<"$1"
  fi
}
denied() { jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$1" >/dev/null 2>&1; }

# No routes: silent, whatever the path.
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")")" ]] || fail "fired with no routes configured"

git config --global --add llmctx.claudeAccount "acme=$HOME/.claude-acme"
git config --global --add llmctx.accountRoute "acme=~/repos/acme"

out="$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")")"
denied "$out" || fail "edit under a routed path on the default account was not denied"
jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out" | grep 'routed to the "acme" Claude account' >/dev/null ||
  fail "denial did not name the expected account"

[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")" "$HOME/.claude-acme")" ]] ||
  fail "edit under a routed path on its own account was denied"

[[ -z "$(run "$(payload Edit "$HOME/repos/personal/x.py" "$HOME")" "$HOME/.claude-acme")" ]] ||
  fail "unrouted path was judged (guard must be routes-only)"

# Reads are judged as writes are (#791): a session on the wrong account must
# not read a routed tree into its context. Read names its file in file_path;
# Grep and Glob name a directory in an optional path, and search the session's
# directory without one.
read_payload() { # <tool> <cwd> <tool_input json>
  jq -cn --arg t "$1" --arg c "$2" --argjson i "$3" '{tool_name:$t, session_id:"test", cwd:$c, tool_input:$i}'
}
routed="$HOME/repos/acme/app"
personal="$HOME/repos/personal"
read_calls() { # <dir> -> one "<label>|<tool>|<cwd>|<tool_input json>" per call that reads <dir>
  printf '%s\n' \
    "Read|Read|$HOME|{\"file_path\":\"$1/x.py\"}" \
    "Grep with a path|Grep|$HOME|{\"pattern\":\"x\",\"path\":\"$1\"}" \
    "Grep without a path|Grep|$1|{\"pattern\":\"x\"}" \
    "Glob with a path|Glob|$HOME|{\"pattern\":\"**/*.py\",\"path\":\"$1\"}" \
    "Glob without a path|Glob|$1|{\"pattern\":\"**/*.py\"}" \
    "Glob with an absolute pattern|Glob|$HOME|{\"pattern\":\"$1/**/*.py\"}"
}
while IFS='|' read -r label tool cwd input; do
  denied "$(run "$(read_payload "$tool" "$cwd" "$input")")" ||
    fail "$label under another account's route was not denied"
done < <(read_calls "$routed")
while IFS='|' read -r label tool cwd input; do
  [[ -z "$(run "$(read_payload "$tool" "$cwd" "$input")")" ]] ||
    fail "$label in an unrouted path was judged"
done < <(read_calls "$personal")
while IFS='|' read -r label tool cwd input; do
  [[ -z "$(run "$(read_payload "$tool" "$cwd" "$input")" "$HOME/.claude-acme")" ]] ||
    fail "$label under its own account's route was denied"
done < <(read_calls "$routed")
touch "$HOME/.claude/.allow-cross-account"
while IFS='|' read -r label tool cwd input; do
  [[ -z "$(run "$(read_payload "$tool" "$cwd" "$input")")" ]] ||
    fail "$label under another account's route was denied with the sentinel present"
done < <(read_calls "$routed")
rm "$HOME/.claude/.allow-cross-account"
# A Glob pattern's leading directory is where it searches, so a relative one
# that climbs out of an unrouted path into a routed tree is judged there, and
# one that stays inside a routed tree's unrouted neighbour is not.
denied "$(run "$(read_payload Glob "$personal" '{"pattern":"../acme/**"}')")" ||
  fail "a Glob pattern climbing from an unrouted path into a routed tree was not denied"
[[ -z "$(run "$(read_payload Glob "$HOME" "{\"pattern\":\"$personal/*.py\",\"path\":\"$routed\"}")")" ]] ||
  fail "a Glob whose absolute pattern leaves a routed path was judged by the path"
# A pattern that can leave its leading directory after a glob character, by a
# `..` or by a path inside braces, searches somewhere the gate cannot name, so
# it asks, as it does for a tool it does not know (#698). A brace that only
# lists file endings is an ordinary pattern and stays silent.
asked() { jq -e '.hookSpecificOutput.permissionDecision == "ask"' <<<"$1" >/dev/null 2>&1; }
for pattern in "{../acme,x}/**" "*/../../acme/**" "{$routed,/tmp}/**/*.py"; do
  asked "$(run "$(read_payload Glob "$personal" "{\"pattern\":\"$pattern\"}")")" ||
    fail "a Glob pattern the gate cannot place, $pattern, did not ask"
done
[[ -z "$(run "$(read_payload Glob "$personal" '{"pattern":"src/**/*.{ts,tsx}"}')")" ]] ||
  fail "a Glob pattern whose braces list file endings was judged"
# Grok's read tools, from the guide Grok 1.0.122 ships (10-hooks.md, "Tool
# Name Aliases"): it maps a Read, Grep or Glob matcher onto them, so the gate
# must know them or it would ask before every read. Their input fields are not
# captured; these cases use Claude Code's.
for case in "read_file|{\"file_path\":\"$routed/x.py\"}" "grep|{\"pattern\":\"x\",\"path\":\"$routed\"}" \
  "list_dir|{\"path\":\"$routed\"}" "List|{\"path\":\"$routed\"}"; do
  denied "$(run "$(read_payload "${case%%|*}" "$HOME" "${case#*|}")")" ||
    fail "Grok's ${case%%|*} under another account's route was not denied"
  [[ -z "$(run "$(read_payload "${case%%|*}" "$HOME" "${case#*|}")" "$HOME/.claude-acme")" ]] ||
    fail "Grok's ${case%%|*} under its own account's route was denied"
done
# A tool the gate does not match stays unjudged.
[[ -z "$(run "$(read_payload WebFetch "$routed" '{"url":"https://example.com"}')")" ]] ||
  fail "WebFetch from a routed directory was judged"

# A Claude Code NotebookEdit names its file in notebook_path (#727), and is
# judged by that file, as an Edit is.
notebook_payload() { # <notebook path> <cwd>
  jq -cn --arg f "$1" --arg c "$2" \
    '{tool_name:"NotebookEdit", session_id:"test", cwd:$c, tool_input:{notebook_path:$f, new_source:"x"}}'
}
denied "$(run "$(notebook_payload "$HOME/repos/acme/app/b.ipynb" "$HOME/repos/personal")")" ||
  fail "a NotebookEdit to a routed notebook, from a personal directory, was not denied"
[[ -z "$(run "$(notebook_payload "$HOME/repos/personal/b.ipynb" "$HOME/repos/acme/app")")" ]] ||
  fail "a NotebookEdit to a personal notebook, from a routed directory, was denied"

# A MultiEdit is judged as an Edit (#811), as the outward gate already judges it.
denied "$(run "$(payload MultiEdit "$HOME/repos/acme/app/x.py" "$HOME/repos/personal")")" ||
  fail "a MultiEdit to a routed file, from a personal directory, was not denied"
[[ -z "$(run "$(payload MultiEdit "$HOME/repos/personal/x.py" "$HOME/repos/acme/app")")" ]] ||
  fail "a MultiEdit to a personal file, from a routed directory, was denied"

denied "$(run "$(payload Bash "" "$HOME/repos/acme/app")")" || fail "Bash with cwd under a routed path was not denied"

# A relative file_path resolves against the payload cwd.
denied "$(run "$(payload Write "x.py" "$HOME/repos/acme/app")")" || fail "relative path under a routed cwd was not denied"

# Bash is judged by the directory the command names, not the session cwd.
bash_payload() { jq -cn --arg c "$1" --arg d "$2" '{tool_name:"Bash", session_id:"test", cwd:$d, tool_input:{command:$c}}'; }
denied "$(run "$(bash_payload "cd $HOME/repos/acme/app && echo hi > y.py" "$HOME/repos/personal")")" ||
  fail "cd into a routed tree from a personal cwd was not denied"
denied "$(run "$(bash_payload "git -C $HOME/repos/acme/app commit -am x" "$HOME/repos/personal")")" ||
  fail "git -C into a routed tree was not denied"
denied "$(run "$(bash_payload "W=$HOME/repos/acme/app; cd \"\$W\" && make" "$HOME/repos/personal")")" ||
  fail "cd through a variable assigned in the same command was not followed"
# #136: the same routed path spelled $HOME/... or ${HOME}/... must be denied
# just like the absolute and ~/... spellings above. Before the fix these fell
# back to the personal session cwd (and sed wrote an error for the bare form).
denied "$(run "$(bash_payload 'cd $HOME/repos/acme/app && echo hi > y.py' "$HOME/repos/personal")")" ||
  fail "cd \$HOME/... into a routed tree was not denied"
denied "$(run "$(bash_payload 'cd ${HOME}/repos/acme/app && echo hi > y.py' "$HOME/repos/personal")")" ||
  fail "cd \${HOME}/... into a routed tree was not denied"
denied "$(run "$(bash_payload 'git -C $HOME/repos/acme/app commit -am x' "$HOME/repos/personal")")" ||
  fail "git -C \$HOME/... into a routed tree was not denied"
[[ -z "$(run "$(bash_payload "cd $HOME/repos/personal && ls" "$HOME/repos/acme/app")")" ]] ||
  fail "cd out of a routed tree was still denied"
# #181: a note written through a heredoc may quote a routed path. The body is
# data, so the write is judged where it lands, not where the prose points.
[[ -z "$(run "$(bash_payload "cat > /tmp/brief.md <<'EOF'
Run:
cd $HOME/repos/acme/app
EOF" "$HOME/repos/personal")")" ]] ||
  fail "a heredoc note quoting a statement-initial cd into a routed tree was denied"
[[ -z "$(run "$(bash_payload "cat > /tmp/brief.md <<'EOF'
Check with git -C $HOME/repos/acme/app status first.
EOF" "$HOME/repos/personal")")" ]] ||
  fail "a heredoc note quoting git -C into a routed tree was denied"
denied "$(run "$(bash_payload "bash <<'EOF'
cd $HOME/repos/acme/app
echo hi > y.py
EOF" "$HOME/repos/personal")")" ||
  fail "a heredoc fed to bash that enters a routed tree was not denied"
denied "$(run "$(bash_payload "cat > /tmp/fix.sh <<'EOF'
cd $HOME/repos/acme/app
echo hi > y.py
EOF
bash /tmp/fix.sh" "$HOME/repos/personal")")" ||
  fail "a script written by a heredoc and run by bash in a routed tree was not denied"
denied "$(run "$(bash_payload "\\. /dev/stdin <<'EOF'
cd $HOME/repos/acme/app
EOF
echo hi > y.py" "$HOME/repos/personal")")" ||
  fail "a heredoc sourced by an escaped . that enters a routed tree was not denied"
# The remediation the denial prints must itself be allowed.
[[ -z "$(run "$(bash_payload "touch $HOME/.claude/.allow-cross-account" "$HOME/repos/acme/app")")" ]] ||
  fail "touching the sentinel from inside the routed tree was denied"
[[ -z "$(run "$(payload Write "$HOME/.claude/.allow-cross-account" "$HOME/repos/acme/app")")" ]] ||
  fail "writing the sentinel with the Write tool was denied"

# Normalisation: .. and symlinks do not escape the route.
denied "$(run "$(payload Edit "$HOME/repos/personal/../acme/app/x.py" "$HOME")")" || fail ".. bypassed the route"
denied "$(run "$(payload Edit "../acme/app/x.py" "$HOME/repos/personal")")" || fail "relative .. bypassed the route"
ln -s "$HOME/repos/acme" "$HOME/acme-link"
denied "$(run "$(payload Edit "$HOME/acme-link/app/x.py" "$HOME")")" || fail "symlink bypassed the route"
denied "$(run "$(payload Edit "$HOME/repos/acme/app/new-dir/new-file.py" "$HOME")")" || fail "a path whose parent does not exist yet escaped the route"
# #810: a file reached through a symlink in the last component, or through
# `<name>/..` after a directory that does not exist, is judged where the call
# lands. A dangling link is judged by where a write through it would create
# the file.
: >"$HOME/repos/acme/app/x.py"
ln -s "$HOME/repos/acme/app/x.py" "$HOME/repos/personal/link.py"
ln -s ../acme/app/new.py "$HOME/repos/personal/dangling.py"
mkdir -p "$HOME/repos/acme/app/sub"
ln -s "$HOME/repos/acme/app/sub" "$HOME/repos/personal/sub-link"
ln -s sub-link/../x.py "$HOME/repos/personal/through-link.py"
climb="$HOME/repos/personal/missing/../../acme/app"
reached_calls() { # one "<label>|<tool>|<cwd>|<tool_input json>" per call that reaches the routed tree
  printf '%s\n' \
    "Read through a symlinked file|Read|$HOME|{\"file_path\":\"$HOME/repos/personal/link.py\"}" \
    "Edit through a symlinked file|Edit|$HOME|{\"file_path\":\"$HOME/repos/personal/link.py\"}" \
    "Write through a dangling symlink|Write|$HOME|{\"file_path\":\"$HOME/repos/personal/dangling.py\"}" \
    "Read through a link whose target climbs out of a linked directory|Read|$HOME|{\"file_path\":\"$HOME/repos/personal/through-link.py\"}" \
    "Read through missing/..|Read|$HOME|{\"file_path\":\"$climb/x.py\"}" \
    "Glob through missing/..|Glob|$HOME/repos/personal|{\"pattern\":\"missing/../../acme/app/**\"}"
}
while IFS='|' read -r label tool cwd input; do
  denied "$(run "$(read_payload "$tool" "$cwd" "$input")")" ||
    fail "$label under another account's route was not denied"
  [[ -z "$(run "$(read_payload "$tool" "$cwd" "$input")" "$HOME/.claude-acme")" ]] ||
    fail "$label under its own account's route was denied"
done < <(reached_calls)
# The path the call names is still judged first, so a symlink inside a routed
# tree is refused as before, wherever it points.
ln -s "$HOME/repos/personal/x.py" "$HOME/repos/acme/app/link-out.py"
denied "$(run "$(payload Edit "$HOME/repos/acme/app/link-out.py" "$HOME")")" ||
  fail "a symlink inside a routed tree was not denied"
# A route set through a symlink, a double slash, or a trailing slash still matches.
git config --global --unset-all llmctx.accountRoute
git config --global --add llmctx.accountRoute "acme=~/acme-link/"
denied "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")")" || fail "route via symlink did not match the real path"
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")" "$HOME/.claude-acme//")" ]] ||
  fail "CLAUDE_CONFIG_DIR with a double trailing slash was not recognised"
git config --global --unset-all llmctx.accountRoute
git config --global --add llmctx.accountRoute "acme=~/repos/acme"

# A relative route never matches; doctor is what reports it (below).
git config --global --add llmctx.accountRoute "acme=repos/acme"
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME/repos")" "$HOME/.claude-acme")" ]] || fail "relative route matched"
git config --global --unset llmctx.accountRoute "acme=repos/acme"

# Longest route wins: a nested tree can belong to the default account.
git config --global --add llmctx.accountRoute "default=~/repos/acme/mine"
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/mine/notes.md" "$HOME")")" ]] || fail "nested route for the default account did not win"
denied "$(run "$(payload Edit "$HOME/repos/acme/mine/notes.md" "$HOME")" "$HOME/.claude-acme")" ||
  fail "nested default route was not enforced against the acme account"

# Sentinel suspends the guard for the active account only.
touch "$HOME/.claude/.allow-cross-account"
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")")" ]] || fail "sentinel did not suspend the guard"
rm "$HOME/.claude/.allow-cross-account"

# A route naming an unregistered account is ignored by the hook (doctor reports it).
git config --global --add llmctx.accountRoute "ghost=~/repos/personal"
[[ -z "$(run "$(payload Edit "$HOME/repos/personal/x.py" "$HOME")")" ]] || fail "unregistered route account was enforced"

# An unregistered CLAUDE_CONFIG_DIR cannot be judged: silent, never a wrong deny.
[[ -z "$(run "$(payload Edit "$HOME/repos/acme/app/x.py" "$HOME")" "$tmp/elsewhere")" ]] || fail "unregistered config dir was judged"

# Doctor: a default= route is valid under --account <other>, and a relative
# route is reported rather than silently never matching.
git config --global --unset-all llmctx.accountRoute
git config --global --add llmctx.accountRoute "acme=~/repos/acme"
git config --global --add llmctx.accountRoute "default=~/repos/acme/mine"
HOME="$HOME" "$SRC/bin/doctor.sh" --json --account acme >"$tmp/doctor.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "account-routes") | .status == "PASS"' "$tmp/doctor.json" >/dev/null ||
  fail "doctor --account failed a valid default route"
git config --global --add llmctx.accountRoute "acme=repos/relative"
HOME="$HOME" "$SRC/bin/doctor.sh" --json >"$tmp/doctor.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "account-routes") | .status == "FAIL" and (.detail | contains("not absolute"))' "$tmp/doctor.json" >/dev/null ||
  fail "doctor did not report a relative route"

echo "account gate tests: passed"
