#!/usr/bin/env bash
set -euo pipefail

# Cover for `agent-harness models` (#751): a model outside Claude and Codex has
# a tier only where this machine's private declaration gives it one, and a
# launch to one also meets the repository's work-context data rule. The
# verdict is run, ask or refuse.
#
# Isolation: a fixture global Git config holds llmctx.modelTiers, and fixture
# repositories hold llmctx.contextProfile. No real configuration is read.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
AH="$SRC/bin/agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/models-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
export GIT_CONFIG_NOSYSTEM=1

fail() {
  echo "models test failed: $*" >&2
  exit 1
}

out="" err="" rc=0
check() { # <repo> <args...>
  local repo="$1"
  shift
  rc=0
  (cd "$repo" && "$AH" models check "$@") >"$tmp/out" 2>"$tmp/err" || rc=$?
  out="$(cat "$tmp/out")"
  err="$(cat "$tmp/err")"
}
verdict_is() { # <what> <verdict> [reason fragment]
  [[ $rc == 0 ]] || fail "$1: rc=$rc out=$out err=$err"
  [[ "$(head -n 1 <<<"$out")" == "verdict: $2" ]] || fail "$1: expected verdict $2: $out"
  [[ -z "${3:-}" || "$out" == *"$3"* ]] || fail "$1: output lacks '$3': $out"
}

repo() { # <name> [work-context body]
  local dir="$tmp/$1"
  git init -q "$dir"
  if [[ $# -ge 2 ]]; then
    printf '%b' "$2" >"$tmp/$1.toml"
    git -C "$dir" config llmctx.contextProfile "$tmp/$1.toml"
  fi
  echo "$dir"
}

plain="$(repo plain)"
egress_on="$(repo egress-on '[ai]\nallow_code_egress = true\n')"
egress_off="$(repo egress-off '[ai]\nallow_code_egress = false\n')"
egress_unset="$(repo egress-unset '[context]\nid = "fixture"\n')"
broken_ctx="$(repo broken '[ai]\nallow_code_egress = "maybe"\n')"

cat >"$tmp/tiers.toml" <<'TOML'
[[model]]
family = "grok"
name = "grok-fixture"
hosting = "hosted"
tier = "sonnet"

[[model]]
family = "qwen"
name = "qwen-fixture:30b"
hosting = "local"
tier = "haiku"

[[model]]
family = "gemini"
name = "gemini-fixture"
hosting = "hosted"
tier = "opus"
TOML

# --- no declaration file: no model outside Claude and Codex has a tier ---

check "$plain" grok-fixture --session opus
verdict_is "undeclared, no file" ask "no tier is declared"
check "$plain" grok-fixture
verdict_is "undeclared, no session" run "tier not compared"

git config --global llmctx.modelTiers "$tmp/tiers.toml"

# --- the tier rule ---

check "$plain" grok-fixture --session opus
verdict_is "declared smaller" run "sonnet is below the session's opus"
check "$plain" grok-fixture --session claude-opus-5-5
verdict_is "full Claude model id" run "below the session's opus"
check "$plain" grok-fixture --session 'opus[1m]'
verdict_is "1M-context alias" run "below the session's opus"
check "$plain" grok-fixture --session sonnet
verdict_is "declared equal" ask "not below the session's sonnet"
check "$plain" gemini-fixture --session sonnet
verdict_is "declared larger" ask "opus is not below the session's sonnet"
check "$plain" not-declared --session fable
verdict_is "undeclared model" ask "no tier is declared for not-declared"
check "$plain" grok-fixture --session gpt-6.2
verdict_is "Codex session, paired tier" run "below the session's opus"
check "$plain" grok-fixture --session gpt-6.1
verdict_is "Codex session, equal tier" ask "not below the session's sonnet"
check "$plain" qwen-fixture:30b --session gpt-6.1
verdict_is "Codex session, older tier" run "haiku is below the session's sonnet"
check "$plain" grok-fixture --session gpt-7
verdict_is "a session model the rule does not rank" ask "cannot tell the tier of the session model gpt-7"
# Every name the rule ranks gets its tier: a declared model in the session's
# own tier asks, one below it runs.
for session in haiku claude-haiku-5-5 'haiku[1m]' gpt-6-luna gpt-6 gpt-5 gpt-5.5; do
  check "$plain" qwen-fixture:30b --session "$session"
  verdict_is "a $session session ranks haiku" ask "haiku is not below the session's haiku"
done
for session in fable claude-fable-5-2 'fable[1m]' gpt-6.3 gpt-6.3-mini; do
  check "$plain" gemini-fixture --session "$session"
  verdict_is "a $session session ranks fable" run "opus is below the session's fable"
done
for session in opus claude-opus-5-5 'opus[1m]' gpt-6.2 gpt-6.2-codex; do
  check "$plain" gemini-fixture --session "$session"
  verdict_is "a $session session ranks opus" ask "opus is not below the session's opus"
  check "$plain" grok-fixture --session "$session"
  verdict_is "a $session session ranks above sonnet" run "sonnet is below the session's opus"
done
for session in sonnet claude-sonnet-5-5 'sonnet[1m]' gpt-6.1 gpt-6.1-mini; do
  check "$plain" grok-fixture --session "$session"
  verdict_is "a $session session ranks sonnet" ask "sonnet is not below the session's sonnet"
  check "$plain" qwen-fixture:30b --session "$session"
  verdict_is "a $session session ranks above haiku" run "haiku is below the session's sonnet"
done

# The rule ranks Claude and Codex models itself.
for ranked in opus claude-sonnet-5-5 gpt-6.2 gpt-6-luna gpt-7 gpt-6.4; do
  check "$plain" "$ranked" --session opus
  [[ $rc == 2 && "$err" == *"ranked by the subagent-model rule"* ]] ||
    fail "a Claude or Codex model was given a declared tier: $ranked rc=$rc $err"
done
# An open-weights model whose name starts gpt- is not a Codex version.
cat >"$tmp/oss.toml" <<'TOML'
[[model]]
family = "gpt-oss"
name = "gpt-oss:20b"
hosting = "local"
tier = "haiku"
TOML
git config --global llmctx.modelTiers "$tmp/oss.toml"
check "$plain" gpt-oss:20b --session sonnet
verdict_is "gpt-oss is not a Codex version" run "below the session's sonnet"
git config --global llmctx.modelTiers "$tmp/tiers.toml"

# --- the data rule ---

check "$egress_on" grok-fixture
verdict_is "hosted, egress allowed" run
check "$egress_off" grok-fixture --session opus
verdict_is "hosted, egress off" refuse "turns code egress off"
check "$egress_unset" grok-fixture --session opus
verdict_is "hosted, egress unstated" ask "allow_code_egress"
check "$egress_off" qwen-fixture:30b --session opus
verdict_is "local, egress off" run "declared local"
check "$egress_off" not-declared
verdict_is "undeclared, egress off" refuse "not declared local"
check "$egress_unset" not-declared
verdict_is "undeclared, egress unstated" ask "allow_code_egress"
check "$broken_ctx" qwen-fixture:30b
verdict_is "invalid work context" refuse "work context"
unexpandable_ctx="$(repo unexpandable)"
git -C "$unexpandable_ctx" config llmctx.contextProfile '~nosuchuser-fixture/off.toml'
check "$unexpandable_ctx" not-declared
verdict_is "a work-context path git cannot expand" refuse "cannot read llmctx.contextProfile"
# git reads an :(optional) path whose file is missing as an unset key (#824).
# That is a binding whose file has gone, not the absence of a work context.
optional_missing="$(repo optional-missing)"
git -C "$optional_missing" config llmctx.contextProfile ":(optional)$tmp/no-such-context.toml"
check "$optional_missing" grok-fixture
verdict_is "an :(optional) binding to a missing file" refuse "optional"
optional_present="$(repo optional-present)"
git -C "$optional_present" config llmctx.contextProfile ":(optional)$tmp/egress-off.toml"
check "$optional_present" grok-fixture --session opus
verdict_is "an :(optional) binding to a file that exists" refuse "turns code egress off"
# Where a wider scope also binds a file, git skips the missing :(optional)
# value and returns the wider one with exit 0. The narrower binding still wins.
git config --global llmctx.contextProfile "$tmp/egress-on.toml"
check "$optional_missing" grok-fixture
verdict_is "an :(optional) binding to a missing file over a wider binding" refuse "optional"
git -C "$optional_missing" config --add llmctx.contextProfile "$tmp/egress-on.toml"
check "$optional_missing" grok-fixture
verdict_is "a later binding in the same file wins over a missing :(optional) one" run
git -C "$optional_missing" config --unset-all llmctx.contextProfile
git -C "$optional_missing" config llmctx.contextProfile ":(optional)$tmp/no-such-context.toml"
git config --global --unset llmctx.contextProfile
# A tilde after the prefix is expanded the way --path expands it.
optional_tilde="$(repo optional-tilde)"
git -C "$optional_tilde" config llmctx.contextProfile ':(optional)~/no-such-context-824.toml'
check "$optional_tilde" grok-fixture
verdict_is "an :(optional) binding with a tilde to a missing file" refuse "optional"
# A refusal outranks a smaller tier.
check "$egress_off" grok-fixture --session fable
verdict_is "refuse outranks run" refuse

# --- the declaration file must be valid, and holds no endpoint ---

bad() { # <what> <toml>
  printf '%b' "$2" >"$tmp/bad.toml"
  git config --global llmctx.modelTiers "$tmp/bad.toml"
  check "$plain" grok-fixture --session opus
  verdict_is "$1" refuse "llmctx.modelTiers"
  [[ "$out" != *"secret-endpoint"* ]] || fail "$1: the file's contents were printed: $out"
}
entry='[[model]]\nfamily = "grok"\nname = "grok-fixture"\nhosting = "hosted"\n'
bad "an endpoint" "${entry}tier = \"sonnet\"\nendpoint = \"https://secret-endpoint.example\"\n"
bad "an unknown tier" "${entry}tier = \"large\"\n"
bad "no tier" "$entry"
bad "an unknown hosting" '[[model]]\nfamily = "grok"\nname = "grok-fixture"\nhosting = "cloud"\ntier = "sonnet"\n'
bad "a duplicate name" "${entry}tier = \"sonnet\"\n${entry}tier = \"haiku\"\n"
bad "a Claude model" '[[model]]\nfamily = "claude"\nname = "opus"\nhosting = "hosted"\ntier = "opus"\n'
bad "a stray table" "[endpoints]\nurl = \"secret-endpoint\"\n"
bad "not TOML" 'model = [ secret-endpoint'
git config --global llmctx.modelTiers "$tmp/missing.toml"
check "$plain" grok-fixture --session opus
verdict_is "a missing file" refuse "llmctx.modelTiers"
git config --global llmctx.modelTiers relative.toml
check "$plain" grok-fixture --session opus
verdict_is "a relative path" refuse "absolute"
git config --global llmctx.modelTiers "$tmp/tiers.toml"
# A Git config that git cannot read is not an unset key.
cp "$GIT_CONFIG_GLOBAL" "$tmp/global.good"
printf '[broken\n' >>"$GIT_CONFIG_GLOBAL"
check "$plain" grok-fixture --session opus
verdict_is "an unreadable Git config" refuse "cannot read llmctx.modelTiers"
cp "$tmp/global.good" "$GIT_CONFIG_GLOBAL"

# --- list, which doctor reads ---

rc=0
"$AH" models list >"$tmp/out" 2>"$tmp/err" || rc=$?
[[ $rc == 0 ]] || fail "models list: rc=$rc $(cat "$tmp/err")"
grep -qx 'grok-fixture	grok	hosted	sonnet' "$tmp/out" || fail "models list lacks the grok entry: $(cat "$tmp/out")"
[[ "$(wc -l <"$tmp/out" | tr -d ' ')" == 3 ]] || fail "models list: expected three entries: $(cat "$tmp/out")"
git config --global --unset llmctx.modelTiers
rc=0
"$AH" models list >"$tmp/out" 2>"$tmp/err" || rc=$?
[[ $rc == 0 && ! -s "$tmp/out" ]] || fail "models list with nothing declared: rc=$rc $(cat "$tmp/out")"

# --- usage ---

check "$plain"
[[ $rc == 2 ]] || fail "check without a model: rc=$rc"
check "$plain" grok-fixture --session
[[ $rc == 2 ]] || fail "--session without a model: rc=$rc"
check "$plain" grok-fixture --repo "$tmp/no-such-dir"
[[ $rc == 2 && "$err" == *"--repo needs a directory"* ]] || fail "--repo naming no directory: rc=$rc $out"
check "$plain" grok-fixture --repo "$tmp/tiers.toml"
[[ $rc == 2 ]] || fail "--repo naming a file: rc=$rc $out"

# --- the copied pairing agrees with the rule ---

# The rule's tier pairing, read from its prose, is the one the command applies.
# shellcheck disable=SC2016 # the backticks are Markdown, not commands
rule_pairs="$(tr -s "\n " "  " <"$SRC/rules/subagent-models.md" | grep -oE '`(fable|opus|sonnet|haiku)` with (gpt-[0-9][0-9.]*|`gpt-6-luna`)' |
  sed -E 's/`//g; s/ with / /')"
[[ "$(wc -l <<<"$rule_pairs" | tr -d ' ')" == 4 ]] || fail "the rule's tier pairing was not found: $rule_pairs"
[[ "$("$AH" models pairing)" == "$rule_pairs" ]] ||
  fail "models pairing disagrees with rules/subagent-models.md: $("$AH" models pairing) vs $rule_pairs"

echo "models test passed"
