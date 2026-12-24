#!/usr/bin/env bash
set -euo pipefail

# Cover for `worktree.sh sessions` (#320): one row per live session in this
# repository, joined from `claude agents --json`, `worktree.sh status --json`
# and the ticket each name's unit points at, with a derived state.
#
# Fakes stand in for both network-facing tools: `claude` answers
# `agents --json` from a fixture, and `gh` answers `pr list` (for status) and
# `api .../issues/<n>[/comments]` from per-number fixtures. A number with no
# fixture fails, as an unreachable API would.
#
# Every case runs under `bash` from PATH and, where it exists, /bin/bash.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
WT="$SRC/bin/worktree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-sessions-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
export HOME="$tmp/home"
mkdir -p "$HOME"

fail() {
  echo "sessions test failed: $*" >&2
  exit 1
}

shells=(bash)
[[ -x /bin/bash ]] && shells+=(/bin/bash)

repo="$tmp/org/demo"
wts="$tmp/org/demo-worktrees"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m root
git -C "$repo" config llmctx.sessionCode ah
for b in feature/10-active feature/11-parked feature/12-done; do
  (cd "$repo" && "$WT" new "$b" >/dev/null 2>&1)
done
mkdir -p "$wts/feature-10-active/sub/dir"

# --- fixtures -----------------------------------------------------------------

fx="$tmp/fx"
mkdir -p "$fx" "$tmp/fakebin"
issue() { # issue <n> <open|closed> [merged]
  jq -n --arg s "$2" --arg m "${3:-}" \
    '{state: $s} + (if $m == "" then {} else {pull_request: {merged_at: (if $m == "merged" then "2026-12-01T00:00:00Z" else null end)}} end)' \
    >"$fx/issue-$1.json"
}
comments() { # comments <n> <first-line>...
  local n="$1"
  shift
  printf '%s\n' "$@" | jq -R '{body: (. + "\nmore text")}' | jq -s . >"$fx/comments-$n.json"
}
echo '[]' >"$fx/prs.json"
issue 10 open
comments 10 'Claimed by session `ah-10-active`, branch `feature/10-active`.'
issue 11 open
comments 11 'Claimed by session `ah-11-parked`, branch `feature/11-parked`.' \
  'An unrelated note' 'Handed off: branch `feature/11-parked`, pushed'
issue 12 closed
issue 14 closed merged
issue 15 open
comments 15 'Handed off: branch `feature/15-x`, not pushed' 'Claimed by session `ah-15-elsewhere`, branch `feature/15-x`.'
issue 16 open
comments 16
# 17 has no fixture: its lookup fails. 18 is open but its comments cannot be
# read. 19 has comments with an empty and a null body.
issue 18 open
issue 19 open
echo '[{"body": ""}, {"body": null}, {"user": "x"}]' >"$fx/comments-19.json"

jq -n --arg wts "$wts" --arg repo "$repo" '[
  {name: "ah-10-active", cwd: "\($wts)/feature-10-active/sub/dir", status: "busy", sessionId: "s10"},
  {name: "ah-11-parked (2)", cwd: "\($wts)/feature-11-parked", status: "idle", sessionId: "s11"},
  {name: "ah-12-done", cwd: "\($wts)/feature-12-done", status: "idle", sessionId: "s12"},
  {name: "ah-pr14-review", cwd: $repo, status: "idle", sessionId: "s14"},
  {name: "ah-docs-plan", cwd: $repo, status: "idle", sessionId: "sp"},
  {name: "Free text name", cwd: $repo, status: "waiting", sessionId: "sf"},
  {name: "ah-15-elsewhere", cwd: "/somewhere/else", status: "idle", sessionId: "s15"},
  {name: "ah-b16w2-wave", cwd: "/somewhere/else", status: "busy", sessionId: "s16"},
  {name: "ah-17-lost", cwd: "/somewhere/else", status: "idle", sessionId: "s17"},
  {name: "ah-11-resumed", cwd: "/somewhere/else", status: "busy", sessionId: "s11b"},
  {name: "ah-18-unreadable", cwd: "/somewhere/else", status: "idle", sessionId: "s18"},
  {name: "ah-19-empty", cwd: "/somewhere/else", status: "idle", sessionId: "s19"},
  {name: "ah-", cwd: "/somewhere/else", status: "idle", sessionId: "sx"},
  {name: "ahx-10-other-repo", cwd: "/somewhere/else", status: "idle", sessionId: "o1"},
  {name: "unrelated", cwd: "/somewhere/else", status: "idle", sessionId: "o2"}
]' >"$fx/agents.json"

cat >"$tmp/fakebin/claude" <<SHIM
#!/bin/sh
case "\$*" in
  "agents --json") cat "$fx/agents.json" ;;
  *) echo "fake claude: unexpected args: \$*" >&2; exit 99 ;;
esac
SHIM
cat >"$tmp/fakebin/gh" <<SHIM
#!/bin/sh
last=""
for a in "\$@"; do last="\$a"; done
case "\$1 \$2" in
  "pr list")
    case " \$* " in
      *" --head "*) cat "$fx/pr-one.json" ;;
      *) cat "$fx/prs.json" ;;
    esac
    ;;
  "api "*)
    case "\$last" in
      */comments) n="\${last%/comments}"; n="\${n##*/}"; f="$fx/comments-\$n.json" ;;
      *) n="\${last##*/}"; f="$fx/issue-\$n.json" ;;
    esac
    [ -f "\$f" ] || { echo "HTTP 404: Not Found" >&2; exit 1; }
    cat "\$f"
    ;;
  *) echo "fake gh: unexpected args: \$*" >&2; exit 99 ;;
esac
SHIM
chmod +x "$tmp/fakebin/claude" "$tmp/fakebin/gh"

# --- the full join ------------------------------------------------------------

for sh in "${shells[@]}"; do
  out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" sessions --json)" ||
    fail "$sh: sessions --json exited non-zero"
  state() { jq -r --arg n "$1" '.sessions[] | select(.name == $n) | .state' <<<"$out"; }
  for pair in ah-10-active=active "ah-11-parked (2)=parked" ah-12-done=done \
    ah-pr14-review=done ah-docs-plan=planning "Free text name=unmatched" \
    ah-15-elsewhere=active ah-b16w2-wave=active ah-17-lost=unknown \
    ah-11-resumed=active ah-18-unreadable=unknown ah-19-empty=active ah-=planning; do
    name="${pair%=*}" want="${pair##*=}"
    [[ "$(state "$name")" == "$want" ]] || fail "$sh: $name was '$(state "$name")', wanted $want"
  done
  # Other repositories' sessions are not taken, by cwd or by a scope that only
  # begins with this one's.
  [[ "$(jq '.sessions | length' <<<"$out")" == 13 ]] ||
    fail "$sh: took $(jq '.sessions | length' <<<"$out") sessions, wanted 13: $(jq -c '[.sessions[].name]' <<<"$out")"
  # The worktree is the one the cwd is in, even from a subdirectory.
  [[ "$(jq -r '.sessions[] | select(.name == "ah-10-active") | .branch' <<<"$out")" == feature/10-active ]] ||
    fail "$sh: ah-10-active was not matched to its worktree from a subdirectory"
  jq -e '.sessions[] | select(.name == "ah-b16w2-wave") | .unit == "b16w2" and .ticket == 16' <<<"$out" >/dev/null ||
    fail "$sh: the wave unit did not point at its parent issue"
  jq -e '.sessionSource == "claude" and .ticketSource == "gh" and .worktreeSource == "status" and .scope == "ah"' <<<"$out" >/dev/null ||
    fail "$sh: wrong header: $(jq -c '{sessionSource, ticketSource, worktreeSource, scope}' <<<"$out")"

  # The text form has one row per session, with its state first and the unit
  # shown where it is not a plain ticket.
  text="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" sessions)"
  grep -Eq '^parked +ah-11-parked \(2\) +#11 open' <<<"$text" || fail "$sh: text row for the parked session: $text"
  grep -Eq '^done +ah-pr14-review +pr14 #14 merged' <<<"$text" || fail "$sh: text row for the merged review: $text"
  grep -Eq '^active +ah-b16w2-wave +b16w2 #16 open' <<<"$text" || fail "$sh: text row for the wave: $text"
done

# --- a tool missing -----------------------------------------------------------

# The allowlist idiom from worktree-status-test.sh: only these tools exist.
mkdir -p "$tmp/minbin"
for tool in bash git jq awk sed grep dirname basename cat head tail mktemp rm sort tr cut env; do
  real="$(command -v "$tool" 2>/dev/null)" || continue
  ln -sf "$real" "$tmp/minbin/$tool"
done

# Each case runs under every shell: "$sh" is invoked by path, so the PATH
# below only decides which other tools exist.
for sh in "${shells[@]}"; do
  rm -f "$tmp/minbin/claude"

  # No claude: nothing to list, and that is said, not printed as an empty list.
  out="$(cd "$repo" && PATH="$tmp/minbin" "$sh" "$WT" sessions --json)" || fail "$sh: sessions without claude exited non-zero"
  jq -e '.sessionSource == "claude-missing" and (.sessions | length) == 0' <<<"$out" >/dev/null ||
    fail "$sh: a missing claude was not reported: $(jq -c '{sessionSource}' <<<"$out")"
  text="$(cd "$repo" && PATH="$tmp/minbin" "$sh" "$WT" sessions)"
  grep -q '^sessions: unknown (claude-missing)' <<<"$text" || fail "$sh: the text form hid a missing claude: $text"

  # No gh: sessions are listed, every ticket state is unknown, and the sessions
  # that need no ticket keep theirs.
  ln -sf "$tmp/fakebin/claude" "$tmp/minbin/claude"
  out="$(cd "$repo" && PATH="$tmp/minbin" "$sh" "$WT" sessions --json)" || fail "$sh: sessions without gh exited non-zero"
  jq -e '.ticketSource == "gh-missing"' <<<"$out" >/dev/null || fail "$sh: a missing gh was not reported"
  [[ "$(jq -r '[.sessions[] | select(.unit != null) | .state] | unique | join(",")' <<<"$out")" == unknown ]] ||
    fail "$sh: without gh a unit session was not unknown: $(jq -c '[.sessions[] | {name, state}]' <<<"$out")"
  [[ "$(jq -r '.sessions[] | select(.name == "ah-docs-plan") | .state' <<<"$out")" == planning ]] ||
    fail "$sh: without gh the planning session lost its state"
  grep -q '^tickets: unknown (gh-missing)' <<<"$(cd "$repo" && PATH="$tmp/minbin" "$sh" "$WT" sessions)" ||
    fail "$sh: the text form hid a missing gh"

  # gh present but failing every lookup (signed out): reported as gh-failed.
  mkdir -p "$tmp/badgh"
  printf '#!/bin/sh\necho "not logged in" >&2\nexit 1\n' >"$tmp/badgh/gh"
  chmod +x "$tmp/badgh/gh"
  out="$(cd "$repo" && PATH="$tmp/badgh:$tmp/minbin" "$sh" "$WT" sessions --json)" || fail "$sh: sessions with a failing gh exited non-zero"
  jq -e '.ticketSource == "gh-failed"' <<<"$out" >/dev/null ||
    fail "$sh: a failing gh was not reported: $(jq -c '{ticketSource}' <<<"$out")"
done

# claude present but failing.
cat >"$tmp/fakebin/claude" <<'SHIM'
#!/bin/sh
echo "not logged in" >&2
exit 1
SHIM
for sh in "${shells[@]}"; do
  out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" sessions --json)" || fail "$sh: sessions with a failing claude exited non-zero"
  jq -e '.sessionSource == "claude-failed" and .sessionError == "not logged in"' <<<"$out" >/dev/null ||
    fail "$sh: a failing claude was not reported: $(jq -c '{sessionSource, sessionError}' <<<"$out")"
done

# A listing must hold exactly one array. Missing JSON is unknown, as is a
# stream of arrays, even when each value on its own is a valid listing.
printf '#!/bin/sh\ncat "%s"\n' "$fx/agents.json" >"$tmp/fakebin/claude"
for listing in $'[]\n[]' '' $' \t\n' null '{'; do
  printf '%s' "$listing" >"$fx/agents.json"
  for sh in "${shells[@]}"; do
    out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" sessions --json)" ||
      fail "$sh: sessions with an unread listing exited non-zero"
    jq -e '.sessionSource == "claude-failed" and
      .sessionError == "claude agents --json did not return a JSON array" and
      .sessions == []' <<<"$out" >/dev/null || fail "$sh: unread listing was not reported: $out"
    text="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" sessions)"
    grep -q '^sessions: unknown (claude-failed: claude agents --json did not return a JSON array)' <<<"$text" ||
      fail "$sh: text hid the unread listing: $text"
  done
done

# An empty list is said, not printed as nothing.
echo '[]' >"$fx/agents.json"
printf '#!/bin/sh\ncat "%s"\n' "$fx/agents.json" >"$tmp/fakebin/claude"
text="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$WT" sessions)"
grep -q '^no sessions in this repository' <<<"$text" || fail "an empty list printed: '$text'"

# The status report treats an unread GitHub list as unknown, too.
for listing in $'[]\n[]' '' $' \t\n'; do
  printf '%s' "$listing" >"$fx/prs.json"
  for sh in "${shells[@]}"; do
    out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" status --json)" ||
      fail "$sh: status with an unread GitHub listing exited non-zero"
    jq -e '.prSource == "gh-failed" and
      .prError == "gh pr list did not return a JSON array" and
      all(.worktrees[]; .prState == "unknown")' <<<"$out" >/dev/null ||
      fail "$sh: status hid the unread GitHub listing: $out"
  done
done

# A truncated status listing falls back by head; an unread answer does
# not prove that branch has no PR.
jq -n '[range(200) | {headRefName: "unrelated", number: ., state: "CLOSED", headRefOid: ""}]' >"$fx/prs.json"
for listing in $'[]\n[]' '' $' \t\n'; do
  printf '%s' "$listing" >"$fx/pr-one.json"
  for sh in "${shells[@]}"; do
    out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$sh" "$WT" status --json)" ||
      fail "$sh: status with an unread per-head listing exited non-zero"
    jq -e '.prSource == "gh-truncated" and all(.worktrees[]; .prState == "unknown")' <<<"$out" >/dev/null ||
      fail "$sh: status treated an unread per-head listing as no PR: $out"
  done
done

echo "sessions tests: passed"
