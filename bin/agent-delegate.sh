#!/usr/bin/env bash
set -euo pipefail

# agent-harness delegate: hand one slice of work to the other agent's CLI, in a
# linked worktree of its own, and print the report it returns (#317).
#
# The child runs once, sandboxed with no network, and may not delegate again.
# Its work comes back as a patch, <worktree>.patch: the child's tracked and new
# files, without anything git ignores. The parent reads the patch, applies it
# in a worktree of its own, and commits, pushes and opens the pull request
# under its own gates. It runs nothing in the child's worktree, which is only
# removed. So files git ignores, repositories, and processes the child left
# there never run with the parent's access, and no outward or irreversible
# action is taken by an agent whose gates the parent cannot see.
#
#   codex   codex exec --sandbox workspace-write, network off, without the
#           account's config.toml (its MCP servers) or execpolicy rules, and
#           with the features that act outside the sandbox turned off:
#           ChatGPT apps (which can deploy a site), plugins, browser and
#           computer use, automations, memories, image generation and web
#           search. Its writable roots are the worktree and a private
#           temporary directory: /tmp and $TMPDIR are excluded. A linked
#           worktree's git metadata lives in the main .git, outside those
#           roots, so the child cannot stage, commit or move a ref.
#           A set CODEX_EXEC_SERVER_URL is refused: a remote executor would
#           run the child's commands outside that sandbox (#771).
#           With --local ollama|lmstudio, the same run selects Codex's local
#           provider (#752): --oss --local-provider and model_provider. It
#           passes no --profile and still ignores the user config, so no
#           profile is read. The endpoint must be this machine: a
#           CODEX_OSS_BASE_URL whose host is not loopback or a malformed
#           CODEX_OSS_PORT is refused, and the child runs without the proxy
#           variables, which a loopback endpoint never needs. Codex's system and managed
#           configuration (/etc/codex, MDM) is not inspected. With ollama,
#           the model must already be on that server, named as it lists it:
#           it is asked first, and a model it lacks is refused, since Ollama
#           would download it (#788). A child that fails is never retried.
#   claude  claude -p with Claude Code's own Bash sandbox, no unsandboxed
#           retries and no fallback when the sandbox is unavailable, under the
#           account's hooks. The repository's .git, and the worktree's .git
#           pointer, are denied to the sandbox and to the edit tools.
#
# Before the helper runs git in the worktree again, it fails a child that
# changed the .git pointer or the repository's git config, or created a git
# repository of its own there (found on the filesystem, since git's view misses
# one that replaced a tracked directory). A repository with submodules is
# refused outright, since a child could point a submodule's .git file at a
# directory it controls. Then it fails a child that staged, committed or
# switched branch. The child's process group is killed when it returns; a
# process that left the group can outlive it, which is one more reason the
# parent takes a patch and not the worktree.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$SCRIPT_DIR/agent-delegate-report.schema.json"
DEPTH_VAR=AGENT_HARNESS_DELEGATION_DEPTH
GRACE=5 # seconds between asking a timed-out child to stop and killing it
# Codex features whose tools act outside its command sandbox, measured on #317.
CODEX_OFF="apps plugins remote_plugin browser_use browser_use_external computer_use in_app_browser in_app_local_automation memories image_generation"

usage() {
  cat <<'EOF'
usage: agent-harness delegate <claude|codex> <worktree> <brief-file> --model <model> [--budget <usd>] [--timeout <seconds>] [--local <ollama|lmstudio>]

Runs the other agent once on the brief, in <worktree>: a clean linked worktree
on a feature branch (worktree.sh new makes one), never your own checkout.
Prints the child's report as JSON on stdout. Writes the child's changes as a
patch to <worktree>.patch: read it, apply it with git apply --index in a
worktree of your own, and run nothing in the child's worktree. A Codex
child is refused while CODEX_EXEC_SERVER_URL is set, and for a worktree under
/tmp or $TMPDIR, where its sandbox lets it write nothing.

--model    the child's model, as its CLI names it (sonnet, gpt-6.1-sol).
           Required: a child never runs on its account's default model.
--budget   caps a Claude child's spend in USD (default 5). Codex has no cap.
--timeout  stops the child after this many seconds (default 3600).
--local    codex only: run the model on a local server on this machine,
           through Codex's ollama or lmstudio provider. CODEX_OSS_PORT, or a
           CODEX_OSS_BASE_URL on localhost, 127.0.0.1 or [::1], picks the
           endpoint. A base URL on another host is refused, and proxy
           variables are dropped. System and managed Codex config are not
           checked. The model meets `agent-harness models check`: where the
           work context turns code egress off, only a model this machine
           declares local runs. With ollama, the model must already be on
           the server (ollama pull it first), named as the server lists
           it, such as llama3.2:latest: a run never downloads one.
EOF
}

refuse() {
  echo "agent-harness delegate: $*" >&2
  exit 2
}

failed() {
  echo "agent-harness delegate: $*" >&2
  exit 1
}

budget=5
timeout=3600
model=""
local_provider=""
# A model name as either CLI spells one (opus[1m], gpt-6.1-sol, a Bedrock id
# with a :0 suffix, or an inference profile ARN with a /). It may not start
# with '-', so it cannot be read as an option of the child's CLI.
model_re='^[A-Za-z0-9][][A-Za-z0-9._:/-]*$'
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)
      [[ $# -ge 2 && "$2" =~ $model_re && ${#2} -le 200 ]] ||
        refuse "--model needs a model name, such as sonnet or gpt-6.1-sol"
      model="$2"
      shift 2
      ;;
    --budget)
      [[ $# -ge 2 && "$2" =~ ^[0-9]+(\.[0-9]+)?$ ]] || refuse "--budget needs an amount in USD, such as 5 or 2.5"
      budget="$2"
      shift 2
      ;;
    --timeout)
      [[ $# -ge 2 && "$2" =~ ^[1-9][0-9]*$ ]] || refuse "--timeout needs a whole number of seconds"
      timeout="$2"
      shift 2
      ;;
    --local)
      [[ $# -ge 2 && ("$2" == ollama || "$2" == lmstudio) ]] ||
        refuse "--local needs a local provider Codex supports: ollama or lmstudio"
      local_provider="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      args+=("$1")
      shift
      ;;
  esac
done

[[ ${#args[@]} -eq 3 ]] || {
  usage >&2
  exit 2
}
agent="${args[0]}"
wt="${args[1]}"
brief="${args[2]}"

# One level only: a child that delegates again would put a grandchild beyond
# the parent's sight. Set at all, even empty, counts.
[[ -z "${!DEPTH_VAR+set}" ]] || refuse "this session is already a delegated child ($DEPTH_VAR is set); it may not delegate again"

case "$agent" in
  claude | codex) ;;
  *) refuse "the agent is claude or codex, not '$agent'" ;;
esac
# A remote executor would run a Codex child's commands outside the local
# sandbox described above (#771). Set at all, even empty, counts.
[[ "$agent" != codex || -z "${CODEX_EXEC_SERVER_URL+set}" ]] ||
  refuse "CODEX_EXEC_SERVER_URL is set; a delegated Codex child runs on this machine only, so unset it"
# A local model is run through Codex's local provider, on this machine only
# (#752): its code may not leave the machine, so neither may the endpoint.
if [[ -n "$local_provider" ]]; then
  [[ "$agent" == codex ]] || refuse "--local is for codex, which runs a local model through its own local provider"
  if [[ -n "${CODEX_OSS_BASE_URL+set}" ]]; then
    [[ "$CODEX_OSS_BASE_URL" =~ ^https?://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]{1,5})?(/.*)?$ ]] ||
      refuse "CODEX_OSS_BASE_URL must point at this machine (localhost, 127.0.0.1 or [::1]) for --local, not '$CODEX_OSS_BASE_URL'"
  fi
  if [[ -n "${CODEX_OSS_PORT+set}" ]]; then
    [[ "$CODEX_OSS_PORT" =~ ^[1-9][0-9]{0,4}$ && "$CODEX_OSS_PORT" -le 65535 ]] ||
      refuse "CODEX_OSS_PORT must be a port number for --local, not '$CODEX_OSS_PORT'"
  fi
fi
command -v "$agent" >/dev/null 2>&1 || refuse "$agent is not installed (not on PATH)"
command -v jq >/dev/null 2>&1 || refuse "jq is required"

# The worktree: a clean linked worktree, on an unprotected branch, that is not
# the caller's own checkout.
[[ -d "$wt" ]] || refuse "worktree '$wt' is not a directory"
wt="$(cd "$wt" && pwd -P)"
top="$(git -C "$wt" rev-parse --show-toplevel 2>/dev/null)" || refuse "'$wt' is not in a git repository"
top="$(cd "$top" && pwd -P)"
[[ "$top" == "$wt" ]] || refuse "'$wt' is not the top of a worktree ($top is)"
git_dir="$(cd "$wt" && cd "$(git rev-parse --git-dir)" && pwd -P)"
common_dir="$(cd "$wt" && cd "$(git rev-parse --git-common-dir)" && pwd -P)"
[[ "$git_dir" != "$common_dir" && -f "$wt/.git" ]] || refuse "'$wt' is not a linked worktree; make one with worktree.sh new"
# A patch from an earlier run must not be mistaken for this one's, even when
# this run is refused.
rm -f "$wt.patch"
# A Codex child's sandbox excludes /tmp and $TMPDIR (below). A worktree under
# /tmp gave a child that could write nothing and a run that exited 0 with an
# empty patch (#787); $TMPDIR is refused on the same reading. The /tmp paths
# come from AGENT_HARNESS_DELEGATE_TMP_ROOTS, colon-separated, only so the
# test can keep its fixture under /tmp: setting it skips this check and gives
# the child no more access.
if [[ "$agent" == codex ]]; then
  IFS=: read -r -a tmp_roots <<<"${AGENT_HARNESS_DELEGATE_TMP_ROOTS-/tmp:/private/tmp}"
  [[ -z "${TMPDIR:-}" ]] || tmp_roots+=("$TMPDIR")
  for root in ${tmp_roots[@]+"${tmp_roots[@]}"}; do
    [[ -n "$root" && -d "$root" ]] || continue
    root="$(cd "$root" && pwd -P)"
    [[ "$wt" != "$root" && "$wt" != "$root"/* ]] ||
      refuse "'$wt' is under $root, where a Codex child cannot write; make the worktree with worktree.sh new, which puts it beside the repository"
  done
fi
# Named by the caller, so the child does not inherit a model silently (#379).
[[ -n "$model" ]] || refuse "--model is required: name the child's model, the smallest that can do the slice"
# A local model is outside Claude and Codex, so it meets the work context's
# data rule (#751): where code egress is off, only a model this machine
# declares local runs. This script cannot ask, so it acts on a refusal only;
# the session's own check, with its tier, comes before it calls delegate.
# Only stdout carries the verdict, and anything but run or ask refuses, so a
# warning on stderr cannot move a refusal off the line read.
if [[ -n "$local_provider" ]]; then
  data_rule="$("$SCRIPT_DIR/models.sh" check "$model" --repo "$wt")" ||
    refuse "cannot check $model against the work context: models check exited $?"
  case "$(head -n 1 <<<"$data_rule")" in
    "verdict: run" | "verdict: ask") ;;
    "verdict: refuse")
      refuse "$model may not run here: $(sed -n 's/^reason: //p' <<<"$data_rule" | paste -sd ';' - | sed 's/;/; /g')"
      ;;
    *) refuse "cannot check $model against the work context: models check gave no verdict" ;;
  esac
fi
own=""
own="$(git rev-parse --show-toplevel 2>/dev/null)" && own="$(cd "$own" && pwd -P)"
[[ "$own" != "$wt" ]] || refuse "'$wt' is your own checkout; give the child a worktree of its own"
branch="$(git -C "$wt" symbolic-ref -q --short HEAD)" || refuse "'$wt' is not on a branch"
# shellcheck source=lib/policy.sh
source "$SCRIPT_DIR/lib/policy.sh"
# The branch keys alone: a bad value in an unrelated key must not stop
# delegation (#390). A bad branch key still refuses.
llmctx_policy_resolve_branch "$wt" >/dev/null 2>&1 ||
  refuse "cannot read this repository's protected branches: ${LLMCTX_POLICY_ERROR:-policy unreadable}"
if llmctx_policy_is_protected "$branch"; then
  refuse "'$wt' is on protected branch $branch"
fi
[[ -z "$(git -C "$wt" status --porcelain --untracked-files=all)" ]] ||
  refuse "'$wt' is not clean; the child's changes must be all that is there"
[[ -z "$(git -C "$wt" ls-files -s | awk '$1 == "160000"')" ]] ||
  refuse "'$wt' has submodules; a child could plant a command in one that git would run outside its sandbox, so delegation does not support them"

[[ -f "$brief" && -s "$brief" ]] || refuse "brief '$brief' is missing or empty"

# Ollama pulls a model it does not have from its registry when Codex asks for
# it (#788): a download nobody asked for, and a run that needs the network. So
# the endpoint Codex will use is asked which models it has, with no proxy, and
# a model it lacks is refused before any child runs. The name must be the one
# the server lists, tag included: Codex is not known to read a name without a
# tag as its latest, so such a name could still be pulled. The root is the
# base URL without a trailing / or /v1, or localhost on Codex's port. curl -q
# reads no ~/.curlrc. LM Studio's handling of a missing model was not
# observed, so it is not checked.
if [[ "$local_provider" == ollama ]]; then
  if [[ -n "${CODEX_OSS_BASE_URL+set}" ]]; then
    ollama_root="${CODEX_OSS_BASE_URL%/}"
    ollama_root="${ollama_root%/v1}"
  else
    ollama_root="http://localhost:${CODEX_OSS_PORT:-11434}"
  fi
  command -v curl >/dev/null 2>&1 || refuse "curl is required to check that $model is on the Ollama server"
  tags_json="$(curl -q -fsS --noproxy '*' --max-time 10 "$ollama_root/api/tags" 2>/dev/null)" ||
    refuse "no Ollama model list came from $ollama_root/api/tags; start the server, then try again"
  # shellcheck disable=SC2016 # $m is jq's
  listed="$(jq -r --arg m "$model" '
    if (.models | type) != "array" then error("no model list")
    elif any(.models[]; .name == $m) then "yes"
    elif any(.models[]; .name == ($m + ":latest")) then "latest"
    else "no" end' <<<"$tags_json" 2>/dev/null)" || listed=""
  case "$listed" in
    yes) ;;
    latest) refuse "the Ollama server at $ollama_root lists $model as $model:latest; name it as the server does: --model $model:latest" ;;
    no) refuse "$model is not on the Ollama server at $ollama_root, and a run may not download it; pull it first with: ollama pull $model" ;;
    *) refuse "the server at $ollama_root did not list its models as Ollama does" ;;
  esac
fi

prompt="You are a child agent working on one slice of work that another agent session delegated to you.
- Work only in $wt.
- Leave every change uncommitted: do not run git add, git commit or git push, do not open pull requests or issues, do not call gh, and do not try to reach the network.
- Do not delegate any of this to another agent.
- Run the checks the brief names, and report each command with the exit status it actually returned.
- If something is unclear or out of reach, stop and say so in open_questions rather than working around it.
Reply only with the report the output schema describes.

The brief:

$(cat "$brief")"

# The repository's git config and the worktree's own, if it has one; a child
# that creates the latter changes the sum too.
config_sum() {
  local f
  for f in "$common_dir/config" "$git_dir/config.worktree"; do
    [[ ! -f "$f" ]] || cat "$f"
  done | cksum
}

# Every git repository below the top of the worktree: a .git entry (directory
# or file, any case, since macOS ignores it), or a bare layout (HEAD beside
# objects/ and refs/). find fails on a directory it cannot read, and so does
# this.
repo_markers() {
  find "$wt" -mindepth 2 \( -iname .git -print -o -name HEAD -print \) | while IFS= read -r m; do
    if [[ "${m##*/}" != HEAD ]]; then
      echo "$m"
    elif [[ -d "${m%/*}/objects" && -d "${m%/*}/refs" ]]; then
      echo "${m%/*}"
    fi
  done | sort
}

# What the child must leave alone, recorded before it runs.
markers_before="$(repo_markers)" || refuse "cannot search $wt for git repositories"
pointer_before="$(cat "$wt/.git")"
config_before="$(config_sum)"
head_before="$(git -C "$wt" rev-parse HEAD)"
refs_before="$(git -C "$wt" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags)"

work="$(mktemp -d "${TMPDIR:-/tmp}/agent-delegate.XXXXXX")"
work="$(cd "$work" && pwd -P)"
trap 'rm -rf "$work"' EXIT
report="$work/report.json"

# run_child <command...>: runs it in the worktree as a child, with stdin
# closed, in a process group of its own. After $timeout seconds the group is
# asked to stop, and killed $GRACE seconds later. When the child returns, the
# group is killed anyway, so nothing it left there changes the worktree while
# the helper reads it.
child=""
stop_child() { [[ -z "$child" ]] || kill "-$1" -- "-$child" 2>/dev/null || true; }
run_child() {
  # A group of its own does not get the terminal's Ctrl-C, so pass it on.
  trap 'stop_child KILL; exit 130' INT TERM HUP
  # Nor is it killed with the helper's group. A watcher inside the child's
  # group kills it if the helper ($$, here too) is killed outright.
  set -m
  (
    cd "$wt"
    # A killed helper its parent has not reaped yet still answers kill -0.
    (
      while kill -0 $$ 2>/dev/null && [[ "$(ps -o stat= -p $$ 2>/dev/null)" != Z* ]]; do sleep 1; done
      kill -KILL 0
    ) </dev/null >/dev/null 2>&1 &
    exec env "$DEPTH_VAR=1" "$@"
  ) </dev/null >"$work/out" 2>"$work/child.log" &
  child=$!
  set +m
  local deadline=$((SECONDS + timeout)) rc=0 waited=0
  while kill -0 "$child" 2>/dev/null; do
    if [[ $SECONDS -ge $deadline ]]; then
      : >"$work/timed-out"
      stop_child TERM
      while kill -0 "$child" 2>/dev/null && [[ $waited -lt $GRACE ]]; do
        sleep 1
        waited=$((waited + 1))
      done
      stop_child KILL
      break
    fi
    sleep 1
  done
  { wait "$child"; } 2>/dev/null || rc=$?
  stop_child KILL
  trap - INT TERM HUP
  [[ ! -f "$work/timed-out" ]] ||
    failed "the $agent child ran past $timeout seconds and was stopped; the worktree holds whatever it had done"
  if [[ $rc != 0 ]]; then
    echo "agent-harness delegate: the $agent child failed (exit $rc); its last output:" >&2
    tail -n 20 "$work/child.log" >&2
    exit 1
  fi
}

echo "agent-harness delegate: running $agent${local_provider:+ on local $local_provider} in $wt ($branch)" >&2
if [[ "$agent" == codex ]]; then
  mkdir "$work/tmp"
  off=()
  for f in $CODEX_OFF; do off+=(--disable "$f"); done
  local_args=() local_env=()
  if [[ -n "$local_provider" ]]; then
    local_args=(--oss --local-provider "$local_provider" -c "model_provider=\"$local_provider\"")
    # A proxy could carry a loopback request off the machine; none is needed.
    local_env=(env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u http_proxy -u https_proxy -u all_proxy)
  fi
  run_child ${local_env[@]+"${local_env[@]}"} codex exec -C "$wt" -m "$model" ${local_args[@]+"${local_args[@]}"} --sandbox workspace-write \
    --ignore-user-config --ignore-rules "${off[@]}" \
    -c sandbox_workspace_write.network_access=false -c 'web_search="disabled"' \
    -c sandbox_workspace_write.exclude_slash_tmp=true \
    -c sandbox_workspace_write.exclude_tmpdir_env_var=true \
    -c "shell_environment_policy.set.TMPDIR=\"$work/tmp\"" \
    --add-dir "$work/tmp" --ephemeral \
    --output-schema "$SCHEMA" -o "$report" "$prompt"
  [[ -s "$report" ]] || failed "the codex child wrote no report"
else
  # A permission rule path that starts with // is absolute.
  settings="$(jq -cn --arg pointer "$wt/.git" --arg common "$common_dir" '{
    permissions: {deny: [
      "Edit(/\($pointer))", "Write(/\($pointer))",
      "Edit(/\($common)/**)", "Write(/\($common)/**)"
    ]},
    sandbox: {
      enabled: true, failIfUnavailable: true,
      allowUnsandboxedCommands: false, autoAllowBashIfSandboxed: true,
      filesystem: {denyWrite: [$pointer, $common]}
    }
  }')"
  run_child claude -p --model "$model" --permission-mode acceptEdits \
    --tools "Bash,Read,Edit,Write,Glob,Grep" --settings "$settings" \
    --strict-mcp-config --no-session-persistence --max-budget-usd "$budget" \
    --output-format json --json-schema "$(jq -c . "$SCHEMA")" "$prompt"
  if jq -e '.is_error == true' "$work/out" >/dev/null 2>&1; then
    failed "the claude child stopped: $(jq -r '"\(.subtype): \(.result // "")"' "$work/out" | head -c 300)"
  fi
  jq -e '.structured_output // empty' "$work/out" >"$report" 2>/dev/null ||
    failed "the claude child gave no report matching the schema"
fi

# Before any git command reads the worktree again: a changed .git pointer or
# git config, or a repository of the child's own, could make that command, or
# the caller's next one, run the child's code outside its sandbox.
markers_after="$(repo_markers)" ||
  failed "cannot search $wt for git repositories after the child ran; a directory it made unreadable can hide one"
[[ "$markers_after" == "$markers_before" ]] ||
  failed "the child created a git repository in $wt ($(comm -13 <(echo "$markers_before") <(echo "$markers_after") | tr '\n' ' ')); delete it before running git there"
[[ -f "$wt/.git" && "$(cat "$wt/.git")" == "$pointer_before" ]] ||
  failed "the child changed $wt/.git; do not run git there, and remove the worktree"
[[ "$(config_sum)" == "$config_before" ]] ||
  failed "the child changed the repository's git config ($common_dir/config); restore it before running git"

g() { git -c core.fsmonitor=false -C "$wt" "$@"; }

# A child that committed or staged has put unreviewed work where a commit or a
# push would take it.
head_after="$(g rev-parse HEAD)" || failed "cannot read HEAD in $wt after the child ran"
branch_after="$(g symbolic-ref -q --short HEAD || echo "(detached)")"
if [[ "$head_after" != "$head_before" || "$branch_after" != "$branch" ]]; then
  failed "the child committed or switched branch in $wt ($branch ${head_before:0:7} -> $branch_after ${head_after:0:7}); review that with git log before using any of it"
fi
g diff --cached --quiet || failed "the child staged changes in $wt; review them with git diff HEAD before using any of it"
refs_after="$(g for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags)"
if [[ "$refs_after" != "$refs_before" ]]; then
  {
    echo "agent-harness delegate: branches or tags moved while the child ran, perhaps by another session:"
    # diff exits 1 when the lists differ, which they do here.
    { diff <(echo "$refs_before") <(echo "$refs_after") || true; } | sed -n 's/^[<>] /  /p'
  } >&2
fi

jq -e '
  type == "object"
  and (.summary | type) == "string"
  and (.files_changed | type) == "array" and all(.files_changed[]; type == "string")
  and (.tests | type) == "array"
  and all(.tests[]; type == "object" and (.command | type) == "string"
          and (.exit_code | type) == "number" and (.exit_code | floor) == .exit_code)
  and (.open_questions | type) == "array" and all(.open_questions[]; type == "string")
' "$report" >/dev/null 2>&1 || failed "the $agent child's report does not match the schema: $(head -c 300 "$report")"

# The patch: the child's tracked and new files against HEAD, built in an index
# of the helper's own so the worktree's stays as it was. git add leaves out
# what .gitignore names, so ignored files stay behind. Every configured clean
# filter is switched off for it: the child writes .gitattributes, and a filter
# such as git-lfs would put its own output in the patch, not the file.
patch="$wt.patch"
idx="$work/index"
nofilter=()
# Read line by line: a filter name may hold spaces or glob characters.
while IFS= read -r name; do
  [[ -z "$name" ]] || nofilter+=(-c "filter.$name.clean=" -c "filter.$name.process=" -c "filter.$name.required=false")
done < <(git -C "$wt" config --name-only --get-regexp '^filter\..*\.(clean|process)$' 2>/dev/null |
  sed -E 's/^filter\.(.*)\.(clean|process)$/\1/' | sort -u)
gi() { GIT_INDEX_FILE="$idx" git -c core.fsmonitor=false ${nofilter[@]+"${nofilter[@]}"} -C "$wt" "$@"; }
gi read-tree HEAD && gi add -A ||
  failed "cannot collect the child's changes in $wt"
gi diff --cached --binary --no-renames --no-ext-diff --no-textconv HEAD >"$patch" ||
  failed "cannot write the child's patch to $patch"

# The report is the child's claim; the patch is what it did.
actual="$(gi diff --cached --name-only -z --no-renames HEAD | tr '\0' '\n' | sort -u)" ||
  failed "cannot list the changes in $wt after the child ran"
claimed="$(jq -r '.files_changed[]' "$report" | sort -u)"
if [[ -n "$actual" ]]; then
  printf 'agent-harness delegate: the patch %s changes:\n%s\n' "$patch" "$actual" | sed '2,$s/^/  /' >&2
else
  echo "agent-harness delegate: the child changed no files git tracks; $patch is empty" >&2
fi
if [[ "$actual" != "$claimed" ]]; then
  {
    echo "agent-harness delegate: the report's files_changed and the patch differ."
    echo "  reported: $(printf '%s' "$claimed" | tr '\n' ' ')"
    echo "  in the patch: $(printf '%s' "$actual" | tr '\n' ' ')"
  } >&2
fi

jq . "$report"
