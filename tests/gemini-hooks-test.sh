#!/usr/bin/env bash
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-gemini-hooks.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source with apostrophe's and spaces"
mkdir -p "$fixture" "$tmp/home" "$tmp/repo with apostrophe's and spaces" "$tmp/scratch"
copy_source_tree "$SRC" "$fixture" bin
HOOK="$fixture/bin/gemini-hooks/gemini-gate.sh"
NOTICE="$fixture/bin/gemini-hooks/environment-notice.sh"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_DIR GIT_WORK_TREE
: >"$GIT_CONFIG_GLOBAL"
repo="$tmp/repo with apostrophe's and spaces"
git -C "$repo" init --quiet -b feature/test
git -C "$repo" config user.name Fixture
git -C "$repo" config user.email fixture@example.invalid
git -C "$repo" -c core.hooksPath=/dev/null commit --quiet --allow-empty -m init

fail() {
  echo "Gemini hooks test failed: $*" >&2
  exit 1
}
payload() {
  jq -nc --arg d "$repo" --arg c "$1" \
    '{hook_event_name:"BeforeTool",cwd:$d,tool_name:"run_shell_command",tool_input:{command:$c}}'
}
run() { GEMINI_PROJECT_DIR="$repo" TMPDIR="$tmp/scratch" bash "$HOOK" <<<"$1"; }
want() {
  local out
  out="$(run "$(payload "$2")")"
  jq -e --arg expected "$1" '.decision == $expected' <<<"$out" >/dev/null || fail "$2: expected $1"
}

# Only command strings reach the gate. None is executed.
G=git
want allow "$G status"
want allow "$G status
$G status"
want deny "$G status
$G push origin main"
want allow "printf '%s' 'a quote: '\'' and spaces'"
want deny "$G reset --hard HEAD~1"
want deny "$G push --force origin feature/test"
want deny "rm -rf /"
want deny "$G push origin HEAD:main"
want deny "$G -C \"$repo\" push origin main"
want allow "$G push origin feature/test"
want allow 'gh issue comment 12 --body-file notes.md'
out="$(run "$(payload "$G push origin main")")"
jq -e '.reason | contains("source:") and contains("Gemini CLI") and (contains("from Codex") | not)' <<<"$out" >/dev/null || fail 'refusal lost policy source or names the wrong runner'
status=0
bash "$fixture/bin/codex-hooks/codex-gate.sh" --runner-name arbitrary <<<"{}" >"$tmp/out" || status=$?
[[ "$status" == 2 && ! -s "$tmp/out" ]] || fail 'shared gate accepted an arbitrary display mode'
for policy in ask remind deny; do
  git -C "$repo" config llmctx.irreversiblePolicy "$policy"
  want deny "$G reset --hard HEAD~1"
done
git -C "$repo" config llmctx.irreversiblePolicy off
want allow "$G reset --hard HEAD~1"
want deny "$G push origin main"
git -C "$repo" config llmctx.irreversiblePolicy typo
want deny "$G reset --hard HEAD~1"
git -C "$repo" config --unset llmctx.irreversiblePolicy
git -C "$repo" config llmctx.protectedBranches 'main release'
want deny "$G push origin release"
git -C "$repo" config --unset llmctx.protectedBranches

# A tool-level dir_path changes where the command runs, relative to the root.
mkdir "$tmp/other"
git -C "$tmp/other" init --quiet -b main
out="$(payload "$G push" | jq '.tool_input.dir_path = "../other"')"
jq -e '.decision == "deny"' <<<"$(run "$out")" >/dev/null || fail 'tool_input.dir_path ignored'
# Root-relative mapping must not accidentally use the payload's nested cwd.
mkdir "$repo/pkg"
out="$(payload "$G push" | jq --arg d "$repo/pkg" '.cwd = $d | .tool_input.dir_path = "../other"')"
jq -e '.decision == "deny"' <<<"$(run "$out")" >/dev/null || fail 'relative dir_path resolved against cwd'
out="$(payload "$G push" | jq --arg d "$tmp/other" '.tool_input.dir_path = $d')"
jq -e '.decision == "deny"' <<<"$(run "$out")" >/dev/null || fail 'absolute dir_path ignored'
out="$(payload "$G status" | jq '.tool_input.dir_path = "."')"
jq -e '.decision == "deny"' <<<"$(GEMINI_PROJECT_DIR='' bash "$HOOK" <<<"$out")" >/dev/null || fail 'relative dir_path guessed without project root'

# Gemini normalizes dir_path before following symlinks to the policy directory.
workspace="$tmp/lexical workspace"
mkdir -p "$workspace/lib/nested" "$workspace/target" "$workspace/lib/target"
ln -s lib/nested "$workspace/alias"
git -C "$workspace/target" init --quiet -b main
git -C "$workspace/target" config llmctx.protectedBranches 'main release'
git -C "$workspace/target" config llmctx.irreversiblePolicy deny
git -C "$workspace/lib/target" init --quiet -b feature/test
git -C "$workspace/lib/target" config llmctx.irreversiblePolicy off
out="$(payload "$G push" | jq '.tool_input.dir_path = "alias/../target"')"
jq -e '.decision == "deny"' <<<"$(GEMINI_PROJECT_DIR="$workspace" bash "$HOOK" <<<"$out")" >/dev/null || fail 'relative dir_path followed symlink before normalizing ..'
for expected in deny allow; do
  if [[ "$expected" == allow ]]; then
    git -C "$workspace/target" config llmctx.protectedBranches release
    git -C "$workspace/target" config llmctx.irreversiblePolicy off
    git -C "$workspace/lib/target" config llmctx.protectedBranches 'feature/test release'
    git -C "$workspace/lib/target" config llmctx.irreversiblePolicy deny
  fi
  for path in target './target//.' alias/../target "$workspace/alias/../target" "/../../$workspace/target"; do
    input="$(payload "$G push" | jq --arg p "$path" '.tool_input.dir_path = $p')"
    out="$(GEMINI_PROJECT_DIR="$workspace" bash "$HOOK" <<<"$input")"
    jq -e --arg expected "$expected" '.decision == $expected' <<<"$out" >/dev/null || fail "dir_path selected wrong policy directory: $path ($expected)"
  done
done
for path in missing/../target "$workspace/missing/../target"; do
  input="$(payload "$G status" | jq --arg p "$path" '.tool_input.dir_path = $p')"
  out="$(GEMINI_PROJECT_DIR="$workspace" bash "$HOOK" <<<"$input")"
  jq -e '.decision == "allow"' <<<"$out" >/dev/null || fail 'canceled nonexistent dir_path component refused'
done
input="$(payload "$G push" | jq '.tool_input.dir_path = "target"')"
out="$(GEMINI_PROJECT_DIR="$workspace/alias/.." bash "$HOOK" <<<"$input")"
jq -e '.decision == "allow"' <<<"$out" >/dev/null || fail 'workspace root was not normalized with dir_path'

# A trailing LF must never select a same-named sibling repository. Neither
# raw paths nor a normal-named symlink to a physical LF path are supported.
plain="$tmp/target"
newline="$plain"$'\n'
mkdir "$plain" "$newline"
git -C "$plain" init --quiet -b feature/test
git -C "$newline" init --quiet -b main
git -C "$newline" config llmctx.protectedBranches 'main release'
ln -s "$newline" "$tmp/alias"
for path in "$plain" "$newline" "$newline/." "$tmp/alias"; do
  expected=deny
  [[ "$path" != "$plain" ]] || expected=allow
  for command in "$G push" "$G push origin HEAD:release"; do
    for field in cwd absolute relative project; do
      input="$(payload "$command")"
      project="$tmp"
      case "$field" in
        cwd) input="$(jq -c --arg p "$path" '.cwd = $p' <<<"$input")" ;;
        absolute) input="$(jq -c --arg p "$path" '.tool_input.dir_path = $p' <<<"$input")" ;;
        relative) input="$(jq -c --arg p "${path#"$tmp"/}" '.tool_input.dir_path = $p' <<<"$input")" ;;
        project)
          project="$path"
          input="$(jq -c '.tool_input.dir_path = "."' <<<"$input")"
          ;;
      esac
      out="$(GEMINI_PROJECT_DIR="$project" bash "$HOOK" <<<"$input")"
      jq -e --arg expected "$expected" '.decision == $expected' <<<"$out" >/dev/null || fail "LF path changed repository: $field"
    done
  done
done

for input in 'not JSON' '{}' '[]' '{} {}' '{"hook_event_name":[],"tool_name":"run_shell_command"}' \
  '{"hook_event_name":"BeforeTool","tool_name":"run_shell_command","cwd":[]}' \
  "$(payload "$G status" | jq '.tool_input.command = ["git", "status"]')" \
  "$(payload "$G status" | jq '.tool_input.command = "git\u0000 status"')" \
  "$(payload "$G status" | jq '.cwd += "\u0000"')" \
  "$(payload "$G status" | jq '.tool_input.dir_path = "bad\u0000path"')" \
  "$(payload "$G status" | jq '.cwd = "/path/that/does/not/exist"')" \
  "$(payload "$G status" | jq '.tool_input.dir_path = 42')"; do
  jq -e '.decision == "deny" and (.reason | length > 0)' <<<"$(run "$input")" >/dev/null || fail 'malformed input allowed'
done
# Re-check scope when manually registered too broadly. Other events and tools
# must not treat their tool_input as a shell command.
for input in '{"hook_event_name":"AfterTool","tool_name":"run_shell_command"}' \
  '{"hook_event_name":"BeforeTool","tool_name":"read_file"}'; do
  jq -e '.decision == "allow"' <<<"$(run "$input")" >/dev/null || fail 'unrelated event/tool judged'
done

# Missing jq cannot serialize JSON, so the documented exit-2 block is used.
mkdir "$tmp/no-jq"
status=0
PATH="$tmp/no-jq" /bin/bash "$HOOK" <<<"$(payload "$G status")" >"$tmp/out" 2>"$tmp/error" || status=$?
[[ "$status" == 2 && ! -s "$tmp/out" && -s "$tmp/error" ]] || fail 'missing jq did not block'

# A missing dependency, delegate failure or invalid protocol is caught by the
# wrapper. The existing delegate can also fail silently; keep that limit visible.
mv "$fixture/bin/codex-hooks/codex-gate.sh" "$tmp/original-gate"
jq -e '.decision == "deny"' <<<"$(run "$(payload "$G status")")" >/dev/null || fail 'missing delegate allowed'
for body in 'exit 1' 'echo invalid' 'echo "{}"'; do
  printf '#!/usr/bin/env bash\n%s\n' "$body" >"$fixture/bin/codex-hooks/codex-gate.sh"
  jq -e '.decision == "deny"' <<<"$(run "$(payload "$G status")")" >/dev/null || fail 'delegate failure allowed'
done
mv "$tmp/original-gate" "$fixture/bin/codex-hooks/codex-gate.sh"
mv "$fixture/bin/lib/target.sh" "$tmp/original-target"
jq -e '.decision == "deny"' <<<"$(run "$(payload "$G status")")" >/dev/null || fail 'missing shared library allowed'
mv "$tmp/original-target" "$fixture/bin/lib/target.sh"
# Simulate an internal library error hidden by the canonical gate's fail-open
# contract. This is explicitly inherited, not a guarantee of fail-closed policy.
printf '\nreturn 1\n' >>"$fixture/bin/lib/target.sh"
jq -e '.decision == "allow"' <<<"$(run "$(payload "$G reset --hard HEAD~1")")" >/dev/null || fail 'inherited fail-open behavior changed'

# SessionStart is advisory. Reuse canonical environment/policy notices, but
# emit Gemini fields without Claude's hookEventName or flow-control claims.
notice_payload="$(jq -nc --arg d "$repo" '{hook_event_name:"SessionStart",cwd:$d,source:"startup"}')"
for path in "$newline" "$newline/." "$tmp/alias"; do
  input="$(jq -c --arg p "$path" '.cwd = $p' <<<"$notice_payload")"
  out="$(PROD_TOKEN=fixture-value-never-print bash "$NOTICE" <<<"$input")"
  jq -e '.systemMessage | contains("unavailable")' <<<"$out" >/dev/null || fail 'LF notice path was accepted'
done
input="$(jq -c '.cwd += "\u0000"' <<<"$notice_payload")"
out="$(bash "$NOTICE" <<<"$input")"
jq -e '.systemMessage | contains("unavailable")' <<<"$out" >/dev/null || fail 'NUL notice path accepted'
out="$(PROD_TOKEN=fixture-value-never-print bash "$NOTICE" <<<"$notice_payload")"
jq -e '.systemMessage | contains("PROD_TOKEN")' <<<"$out" >/dev/null || fail 'production notice missing'
jq -e '.hookSpecificOutput.additionalContext | contains("R10")' <<<"$out" >/dev/null || fail 'agent notice missing'
[[ "$out" != *fixture-value-never-print* && "$out" != *hookEventName* ]] || fail 'notice leaked a value or wrong event schema'
jq -e 'has("decision") == false and has("continue") == false' <<<"$out" >/dev/null || fail 'notice claims to gate startup'
out="$(bash "$NOTICE" <<<'not JSON' 2>"$tmp/error")"
jq -e '.systemMessage | contains("unavailable")' <<<"$out" >/dev/null || fail 'notice failure silent'
[[ -z "$(PROD_TOKEN=1 bash "$NOTICE" <<<'{"hook_event_name":"BeforeTool"}')" ]] || fail 'notice judged wrong event'
# Bound-context mismatches and lowered policy use the same canonical messages.
printf '[context]\nid="fixture"\n[cloud]\naws_profile="fixture-read"\n' >"$tmp/context.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/context.toml"
git -C "$repo" config llmctx.irreversiblePolicy off
out="$(AWS_PROFILE=fixture-other bash "$NOTICE" <<<"$notice_payload")"
jq -e '.hookSpecificOutput.additionalContext | contains("AWS environment notice") and contains("irreversiblePolicy")' <<<"$out" >/dev/null || fail 'canonical environment/policy notice lost'

echo 'Gemini hooks tests: passed'
