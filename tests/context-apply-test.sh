#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-client-apply.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
mkdir -p "$HOME/.claude" "$HOME/.claude-acme"

fail() {
  echo "client apply test failed: $*" >&2
  exit 1
}

# The shipped work-context example parses: with no account registered yet it
# must fail on exactly that, not on the TOML.
out="$("$SRC/bin/agent-harness" context apply "$SRC/templates/work-context.example.toml" 2>&1 || true)"
grep -q 'not registered' <<<"$out" || fail "example profile did not reach the account check: $out"

git config --global --add llmctx.claudeAccount "acme=$HOME/.claude-acme"

context_profile="$tmp/context.toml"
cat >"$context_profile" <<'TOML'
[context]
id = "acme"
name = "Acme work context"

[providers.claude]
mode = "dedicated"
account = "acme"
models = ["haiku"]
max_effort = "medium"
TOML
"$SRC/bin/agent-harness" context apply "$context_profile" >/dev/null ||
  fail "context apply failed"
jq -e '.availableModels == ["haiku"] and .maxEffortLevel == "medium"' \
  "$HOME/.claude-acme/settings.json" >/dev/null ||
  fail "context apply did not write its policy"

printf '[context]\nid = "off"\n[providers.claude]\nmode = "disabled"\n' >"$context_profile"
"$SRC/bin/agent-harness" context apply "$context_profile" >/dev/null 2>&1 &&
  fail "disabled Claude provider was applied"

profile="$tmp/acme.toml"
cat >"$profile" <<'TOML'
# a comment
[client]
slug = "acme"   # trailing comment
name = "Acme Financial Ltd"

[ai]
agents_allowed = true
account = "acme"
models = ["opus", "sonnet"]   # aliases
max_effort = "high"

[infra]
kubeconfig = "~/.kube/configs/acme.yaml"
TOML

# Existing local settings must survive untouched.
printf '%s\n' '{"theme":"dark","permissions":{"allow":["Private(x)"]},"maxEffortLevel":"xhigh"}' >"$HOME/.claude-acme/settings.json"

if "$SRC/bin/agent-harness" client apply "$profile" --check >/dev/null 2>&1; then
  fail "--check reported current before anything was applied"
fi
"$SRC/bin/agent-harness" client apply "$profile" >/dev/null || fail "apply failed"
s="$HOME/.claude-acme/settings.json"
jq -e '.availableModels == ["opus","sonnet"] and .enforceAvailableModels == true and .maxEffortLevel == "high"' "$s" >/dev/null ||
  fail "policy keys were not written"
jq -e '.theme == "dark" and .permissions.allow == ["Private(x)"]' "$s" >/dev/null || fail "unrelated keys were not preserved"
jq -e 'has("availableModels") | not' "$HOME/.claude/settings.json" >/dev/null 2>&1 || [[ ! -f "$HOME/.claude/settings.json" ]] ||
  fail "policy leaked into the default account"
"$SRC/bin/agent-harness" client apply "$profile" --check >/dev/null || fail "--check did not report current after apply"

# Hand-edit downstream is drift, and --check changes nothing.
jq '.maxEffortLevel = "max"' "$s" >"$s.tmp" && mv "$s.tmp" "$s"
if "$SRC/bin/agent-harness" client apply "$profile" --check >/dev/null 2>&1; then
  fail "--check missed drift"
fi
jq -e '.maxEffortLevel == "max"' "$s" >/dev/null || fail "--check modified the file"
"$SRC/bin/agent-harness" client apply "$profile" >/dev/null
jq -e '.maxEffortLevel == "high"' "$s" >/dev/null || fail "re-apply did not restore the policy"

# All three keys are managed: dropping models from the profile lifts the restriction.
sed -i.bak '/^models/d' "$profile" && rm -f "$profile.bak"
if "$SRC/bin/agent-harness" client apply "$profile" --check >/dev/null 2>&1; then
  fail "--check reported current while a stale allowlist was still enforced"
fi
"$SRC/bin/agent-harness" client apply "$profile" >/dev/null || fail "effort-only profile failed"
jq -e '(has("availableModels") | not) and (has("enforceAvailableModels") | not) and .maxEffortLevel == "high"' "$s" >/dev/null ||
  fail "dropping models did not lift the restriction"
"$SRC/bin/agent-harness" client apply "$profile" --check >/dev/null || fail "--check not current after lifting the restriction"

# An empty settings file used to make apply a silent no-op that reported
# success; it is now treated as {} and becomes a valid object.
: >"$s"
"$SRC/bin/agent-harness" client apply "$profile" >/dev/null || fail "apply onto an empty file failed"
jq -e 'type == "object" and .maxEffortLevel == "high"' "$s" >/dev/null || fail "empty file did not become a valid settings object"
printf '%s\n' '[]' >"$s"
"$SRC/bin/agent-harness" client apply "$profile" >/dev/null 2>&1 && fail "non-object settings were accepted"
printf '%s\n' '{}' >"$s"

# Claude Code's own aliases, with a context suffix, are expressible.
bad="$tmp/bad.toml"
printf '[ai]\naccount = "acme"\nmodels = ["opusplan", "sonnet[1m]", "default"]\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null || fail "real model aliases were refused"

# Validation refuses rather than guesses.
bad="$tmp/bad.toml"
printf '[ai]\naccount = "acme"\nmax_effort = "turbo"\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null 2>&1 && fail "bad effort was accepted"
printf '[ai]\naccount = "acme"\nmodels = ["gpt-5"]\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null 2>&1 && fail "non-claude model was accepted"
printf '[ai]\naccount = "nobody"\nmax_effort = "high"\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null 2>&1 && fail "unregistered account was accepted"
printf '[ai]\nmax_effort = "high"\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null 2>&1 && fail "missing account was accepted"
printf '[ai]\naccount = "acme"\nagents_allowed = true\n' >"$bad"
"$SRC/bin/agent-harness" client apply "$bad" >/dev/null 2>&1 && fail "profile with no policy keys was accepted"
"$SRC/bin/agent-harness" client apply "$tmp/missing.toml" >/dev/null 2>&1 && fail "missing file was accepted"
"$SRC/bin/agent-harness" client frobnicate >/dev/null 2>&1 && fail "unknown subcommand was accepted"

# A work context split into a definition (the client's policy and model limits)
# and a binding (one person's account), as workstation stores it (issue #176).
definition="$tmp/definition.toml"
binding="$tmp/binding.toml"
cat >"$definition" <<'TOML'
[context]
id = "acme"
name = "Acme work context"

[providers.claude]
policy = "dedicated"
models = ["sonnet"]
max_effort = "low"
TOML
cat >"$binding" <<'TOML'
[binding]
context = "acme"

[providers.claude]
account = "acme"
TOML
printf '%s\n' '{"theme":"dark"}' >"$s"
"$SRC/bin/agent-harness" context apply "$definition" --binding "$binding" >/dev/null || fail "split apply failed"
jq -e '.availableModels == ["sonnet"] and .maxEffortLevel == "low" and .theme == "dark"' "$s" >/dev/null ||
  fail "split apply did not write the definition's limits to the binding's account"
"$SRC/bin/agent-harness" context apply "$definition" --binding "$binding" --check >/dev/null ||
  fail "--check was not current after a split apply"
# The account defaults to the context ID, as in workstation.
printf '[binding]\ncontext = "acme"\n' >"$binding"
"$SRC/bin/agent-harness" context apply "$definition" --binding "$binding" --check >/dev/null ||
  fail "a binding without an account did not default to the context ID"
expect_refusal() { # expect_refusal <label> <pattern> <args...>
  local label="$1" pattern="$2" out
  shift 2
  if out="$("$SRC/bin/agent-harness" context apply "$@" 2>&1)"; then fail "$label was accepted"; fi
  grep -q "$pattern" <<<"$out" || fail "$label: unclear error: $out"
}
printf '[binding]\ncontext = "other"\n' >"$binding"
expect_refusal "a binding for another context" 'binds context "other"' "$definition" --binding "$binding"
printf '[binding]\ncontext = "acme"\n\n[providers.claude]\naccount = "acme"\nmax_effort = "max"\n' >"$binding"
expect_refusal "model limits in a binding" "belongs in the definition" "$definition" --binding "$binding"
printf '[binding]\ncontext = "acme"\n' >"$binding"
printf '[context]\nid = "acme"\n\n[providers.claude]\naccount = "acme"\nmax_effort = "low"\n' >"$tmp/combined-def.toml"
expect_refusal "an account in the definition alongside --binding" "belongs in the binding" "$tmp/combined-def.toml" --binding "$binding"
# The split format has no mode in either file, so both refusals give the same
# advice rather than each sending mode to the other file (#547).
mode_advice='mode .* has no place in the split format: remove it. The definition sets policy ("dedicated" or "disabled", or none for an account shared with another context) and the binding sets account or shared_with'
printf '[context]\nid = "acme"\n\n[providers.claude]\nmode = "dedicated"\nmax_effort = "low"\n' >"$tmp/mode-def.toml"
expect_refusal "mode in the definition alongside --binding" "$mode_advice" "$tmp/mode-def.toml" --binding "$binding"
printf '[binding]\ncontext = "acme"\n\n[providers.claude]\nmode = "dedicated"\n' >"$tmp/mode-binding.toml"
expect_refusal "mode in a binding" "$mode_advice" "$definition" --binding "$tmp/mode-binding.toml"
# A disabled mode is still mode: under --binding it gets the same advice (#549).
printf '[context]\nid = "acme"\n\n[providers.claude]\nmode = "disabled"\n' >"$tmp/mode-off-def.toml"
expect_refusal "a disabled mode in the definition alongside --binding" "$mode_advice" "$tmp/mode-off-def.toml" --binding "$binding"
printf '[context]\nid = "acme"\n\n[providers.claude]\npolicy = "disabled"\nmax_effort = "low"\n' >"$tmp/off.toml"
expect_refusal "a disabled policy with a binding" "disabled" "$tmp/off.toml" --binding "$binding"
printf '[context]\nid = "acme"\n\n[providers.claude]\npolicy = "disabled"\naccount = "acme"\nmax_effort = "low"\n' >"$tmp/off.toml"
expect_refusal "a disabled policy in a combined file" "disabled" "$tmp/off.toml"
expect_refusal "a missing binding file" "no such binding" "$definition" --binding "$tmp/no-binding.toml"
printf '[binding]\ncontext = "acme"\n\n[providers.claude]\nshared_with = "personal"\n' >"$binding"
expect_refusal "a binding that shares another context's account" "shares another context" "$definition" --binding "$binding"
"$SRC/bin/agent-harness" context apply "$definition" --binding >/dev/null 2>&1 && fail "--binding without a file was accepted"

echo "client apply tests: passed"
