#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-doctor-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
copy="$tmp/source"
test_home="$tmp/home"
mkdir -p "$copy" "$test_home"
copy_source_tree "$SRC" "$copy"
rm -rf "$copy/skills" "$copy/vendor"
mkdir -p "$copy/skills/codebase-design" "$copy/vendor/example-vendor"
printf '%s\n' '# Codebase design' >"$copy/skills/codebase-design/SKILL.md"
printf '%s\n' '# Example vendor' >"$copy/vendor/example-vendor/SKILL.md"
git -C "$copy" init -q
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME

# Private machine settings may be installed before agent-harness. Installation
# must preserve keys this public repository does not own.
mkdir -p "$test_home/.claude"
printf '%s\n' '{"permissions":{"allow":["Private(example)"]},"theme":"dark"}' \
  >"$test_home/.claude/settings.json"

fail() {
  echo "doctor test failed: $*" >&2
  exit 1
}

# Exercise only the source diagnostic block: no installed client or adapters
# are needed to distinguish file kinds, permissions and linked guidance.
# Variables below are consumed by the extracted diagnostic block.
# shellcheck disable=SC2034
(
  guidance_tmp="$tmp/guidance"
  mkdir -p "$guidance_tmp"
  sed -n '/^# These are file-level observations only\./,/^adapter_check=/p' "$SRC/bin/doctor.sh" | sed '$d' >"$guidance_tmp/check.sh"
  guidance_accounts=""
  for name in absent empty normal directory dangling symlink hardlink reverse-link acl base-directory base-empty base-missing base-unreadable unreadable blocked search-only missing-home invalid-home; do
    folder="$guidance_tmp/$name"
    mkdir -p "$folder"
    printf 'fallback\n' >"$folder/AGENTS.md"
    case "$name" in
      absent | missing-home | invalid-home) ;;
      empty) : >"$folder/AGENTS.override.md" ;;
      directory) mkdir "$folder/AGENTS.override.md" ;;
      dangling) ln -s missing "$folder/AGENTS.override.md" ;;
      symlink) ln -s AGENTS.md "$folder/AGENTS.override.md" ;;
      hardlink) ln "$folder/AGENTS.md" "$folder/AGENTS.override.md" ;;
      reverse-link)
        mv "$folder/AGENTS.md" "$folder/AGENTS.override.md"
        ln -s AGENTS.override.md "$folder/AGENTS.md"
        ;;
      *) printf 'override\n' >"$folder/AGENTS.override.md" ;;
    esac
    guidance_accounts="${guidance_accounts}${name}"$'\t'"${folder}"$'\n'
  done
  mv "$guidance_tmp/base-directory/AGENTS.md" "$guidance_tmp/base-directory/saved"
  mkdir "$guidance_tmp/base-directory/AGENTS.md"
  : >"$guidance_tmp/base-empty/AGENTS.md"
  mv "$guidance_tmp/base-missing/AGENTS.md" "$guidance_tmp/base-missing/saved"
  chmod 000 "$guidance_tmp/base-unreadable/AGENTS.md" "$guidance_tmp/unreadable/AGENTS.override.md"
  chmod 600 "$guidance_tmp/blocked"
  chmod 300 "$guidance_tmp/search-only"
  mv "$guidance_tmp/missing-home" "$guidance_tmp/saved-home"
  mv "$guidance_tmp/invalid-home" "$guidance_tmp/saved-invalid"
  : >"$guidance_tmp/invalid-home"
  acl_added=0
  trap 'if [[ "$acl_added" -eq 1 ]]; then /bin/chmod -N "$guidance_tmp/acl/AGENTS.override.md"; fi; chmod 700 "$guidance_tmp/blocked" "$guidance_tmp/search-only"; chmod 600 "$guidance_tmp/base-unreadable/AGENTS.md" "$guidance_tmp/unreadable/AGENTS.override.md"' EXIT
  acl_enforced=0
  if [[ "$(uname -s)" == Darwin ]] && command -v python3 >/dev/null 2>&1 &&
    /bin/chmod +a 'everyone deny readattr' "$guidance_tmp/acl/AGENTS.override.md" 2>/dev/null; then
    acl_added=1
    if python3 - "$guidance_tmp/acl/AGENTS.override.md" <<'PYTHON'; then
import errno
import os
import sys
try:
    os.lstat(sys.argv[1])
except OSError as exc:
    sys.exit(0 if exc.errno == errno.EACCES else 1)
sys.exit(1)
PYTHON
      acl_enforced=1
    fi
  fi
  if [[ "$acl_enforced" -ne 1 ]]; then
    echo 'SKIP: macOS file readattr ACL denial is unavailable or not enforced'
  fi
  add_check() {
    jq -cn --arg id "$1" --arg status "$2" --arg detail "$3" --arg remediation "$4" \
      '{id:$id,status:$status,detail:$detail,remediation:$remediation}' >>"$guidance_tmp/checks.jsonl"
  }
  account="" codex_accounts_error="" codex_accounts="$guidance_accounts" LLMCTX_ACCOUNT_DEFAULT_NAME=absent
  source "$guidance_tmp/check.sh"
  jq -s . "$guidance_tmp/checks.jsonl" >"$guidance_tmp/checks.json"
  guidance_assert() {
    jq -e --arg id "codex-global-guidance${1}" "any(.[]; .id == \$id and ($2))" "$guidance_tmp/checks.json" >/dev/null ||
      fail "Codex guidance $1: $2"
  }
  guidance_assert '' '.status == "PASS" and (.detail | contains("is absent"))'
  guidance_assert '[empty]' '.status == "PASS" and (.detail | contains("empty")) and (.detail | contains("if loaded"))'
  guidance_assert '[normal]' '.status == "REVIEW" and (.detail | contains("if loaded")) and (.detail | contains("readable nonempty regular fallback"))'
  for name in directory dangling invalid-home; do
    guidance_assert "[$name]" '.status != "PASS" and (.detail | contains("is absent") | not)'
  done
  guidance_assert '[missing-home]' '.status == "NOT_VERIFIED" and (.detail | contains("is absent") | not)'
  if [[ "$acl_enforced" -eq 1 ]]; then
    guidance_assert '[acl]' '.status == "NOT_VERIFIED" and (.detail | contains("is absent") | not)'
  fi
  for name in normal symlink hardlink reverse-link; do
    guidance_assert "[$name]" '(.remediation | test("establish an independent readable fallback.*before.*moving")) and (.remediation | contains("move the override path aside to use") | not)'
  done
  for name in symlink hardlink; do
    guidance_assert "[$name]" '.status == "REVIEW" and (.remediation | contains("moving")) and (.remediation | test("empty|remove") | not)'
    [[ "$(cat "$guidance_tmp/$name/AGENTS.md")" == fallback ]] || fail "linked fallback was changed"
  done
  # This readable fallback depends on the override's name. Moving only the
  # override breaks it, so the remedy must require an independent guide first.
  mv "$guidance_tmp/reverse-link/AGENTS.override.md" "$guidance_tmp/reverse-link/saved"
  [[ -L "$guidance_tmp/reverse-link/AGENTS.md" && ! -e "$guidance_tmp/reverse-link/AGENTS.md" ]] || fail 'reverse-link fixture did not become dangling'
  mv "$guidance_tmp/reverse-link/saved" "$guidance_tmp/reverse-link/AGENTS.override.md"
  for name in base-directory base-empty base-missing; do
    guidance_assert "[$name]" '(.detail | contains("readable nonempty regular fallback") | not) and (.remediation | contains("to use") | not)'
  done
  # Root and some ACL environments retain access despite chmod; do not claim
  # permission coverage unless the running user's access predicates enforce it.
  if [[ ! -r "$guidance_tmp/unreadable/AGENTS.override.md" ]]; then
    guidance_assert '[unreadable]' '.status == "NOT_VERIFIED" and (.detail | contains("takes precedence") | not)'
  else
    echo 'SKIP: override permission denial is not enforced for this user'
  fi
  if [[ ! -r "$guidance_tmp/base-unreadable/AGENTS.md" ]]; then
    guidance_assert '[base-unreadable]' '(.detail | contains("readable nonempty regular fallback") | not)'
  else
    echo 'SKIP: fallback permission denial is not enforced for this user'
  fi
  if [[ ! -x "$guidance_tmp/blocked" ]]; then
    guidance_assert '[blocked]' '.status == "NOT_VERIFIED" and (.detail | contains("is absent") | not)'
  else
    echo 'SKIP: directory search denial is not enforced for this user'
  fi
  guidance_assert '[search-only]' '.status == "REVIEW" and (.detail | contains("is nonempty"))'
  # Search permission suffices to verify an absent known filename; listing the
  # account directory must not be required.
  mv "$guidance_tmp/search-only/AGENTS.override.md" "$guidance_tmp/search-only/saved"
  : >"$guidance_tmp/checks.jsonl"
  source "$guidance_tmp/check.sh"
  jq -s . "$guidance_tmp/checks.jsonl" >"$guidance_tmp/checks.json"
  guidance_assert '[search-only]' '.status == "PASS" and (.detail | contains("is absent"))'
  # An unavailable metadata probe must never certify absence. A failing
  # executable also covers shim/startup errors without changing the real PATH.
  (
    python3() { return 2; }
    : >"$guidance_tmp/checks.jsonl"
    source "$guidance_tmp/check.sh"
    jq -s . "$guidance_tmp/checks.jsonl" >"$guidance_tmp/checks.json"
    guidance_assert '' '.status == "NOT_VERIFIED" and (.detail | contains("is absent") | not)'
  )
  mkdir -p "$guidance_tmp/no-python"
  ln -s "$(command -v jq)" "$guidance_tmp/no-python/jq"
  : >"$guidance_tmp/checks.jsonl"
  PATH="$guidance_tmp/no-python" source "$guidance_tmp/check.sh"
  jq -s . "$guidance_tmp/checks.jsonl" >"$guidance_tmp/checks.json"
  guidance_assert '' '.status == "NOT_VERIFIED" and (.detail | contains("is absent") | not)'
  : >"$guidance_tmp/checks.jsonl"
  account=default
  source "$guidance_tmp/check.sh"
  [[ ! -s "$guidance_tmp/checks.jsonl" ]] || fail 'Claude-only scope included Codex guidance'
)

# shellcheck source=fixtures/codex-stub-path.sh
source "$SCRIPT_DIR/fixtures/codex-stub-path.sh"

if HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/missing.json"; then
  fail "unconfigured machine was reported healthy"
fi
jq -e '.healthy == false and any(.checks[]; .id == "adapters" and .status == "FAIL")' "$tmp/missing.json" >/dev/null ||
  fail "missing adapters were not reported"

HOME="$test_home" "$copy/install.sh" >/dev/null
# The hook-entry count is read from what this repository DECLARES rather than
# written as a literal. The invariant being pinned is "installation added the
# entries claude/settings.json declares and no others" — a hardcoded number
# says nothing about that, and breaks on every hook added thereafter, which is
# a test failure that teaches nothing.
declared_hooks="$(jq '.hooks.PreToolUse | length' "$copy/claude/settings.json")"
jq -e --argjson n "$declared_hooks" \
  '.permissions.allow == ["Private(example)"] and .theme == "dark" and (.hooks.PreToolUse | length) == $n' \
  "$test_home/.claude/settings.json" >/dev/null || fail "private Claude settings were not preserved"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/healthy.json" ||
  fail "installed machine was reported unhealthy"
jq -e '.healthy == true and all(.checks[]; .status != "FAIL")' "$tmp/healthy.json" >/dev/null ||
  fail "healthy JSON contained a failure"
jq -e 'any(.checks[]; .id == "codex-guidance-coverage" and .status == "NOT_VERIFIED")' "$tmp/healthy.json" >/dev/null ||
  fail "Codex guidance coverage was presented as verified"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json --account default >"$tmp/claude-only.json" ||
  fail "Claude-only account check failed"
jq -e 'all(.checks[]; (.id | startswith("codex-global-guidance")) or (.id | startswith("codex-guidance-coverage")) | not)' \
  "$tmp/claude-only.json" >/dev/null || fail "Claude-only account check included Codex guidance checks"
jq -e '.scope == "installation-and-accounts" and .estateChecked == false' "$tmp/healthy.json" >/dev/null ||
  fail "doctor health did not disclose its limited scope"

# Model tiers (#751): doctor reports what this machine declares, and a file it
# cannot read is a failure, reported without the file's contents.
jq -e 'any(.checks[]; .id == "model-tiers" and .status == "PASS" and (.detail | contains("unset")))' "$tmp/healthy.json" >/dev/null ||
  fail "doctor did not report that no model tiers are declared"
printf '[[model]]\nfamily = "grok"\nname = "grok-fixture"\nhosting = "hosted"\ntier = "sonnet"\n' >"$tmp/tiers.toml"
git config --global llmctx.modelTiers "$tmp/tiers.toml"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/tiers.json" ||
  fail "a valid model-tier file made doctor fail"
jq -e 'any(.checks[]; .id == "model-tiers" and .status == "PASS" and (.detail | contains("grok-fixture (grok, hosted, tier sonnet)")))' "$tmp/tiers.json" >/dev/null ||
  fail "doctor did not report the declared model tier"
printf '[[model]]\nname = "secret-endpoint-text" [\n' >"$tmp/tiers.toml"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/bad-tiers.json"; then
  fail "an invalid model-tier file was reported healthy"
fi
jq -e 'any(.checks[]; .id == "model-tiers" and .status == "FAIL")' "$tmp/bad-tiers.json" >/dev/null ||
  fail "an invalid model-tier file was not reported"
! grep -q secret-endpoint-text "$tmp/bad-tiers.json" || fail "doctor printed the model-tier file's contents"
git config --global --unset llmctx.modelTiers
# doctor reads the key as models check does, so a key set only in system
# config is checked too, not reported as unset.
printf '[llmctx]\n\tmodelTiers = %s\n' "$tmp/tiers.toml" >"$tmp/system.gitconfig"
if HOME="$test_home" env -u GIT_CONFIG_NOSYSTEM GIT_CONFIG_SYSTEM="$tmp/system.gitconfig" \
  "$copy/bin/agent-harness" doctor --json >"$tmp/system-tiers.json"; then
  fail "an invalid model-tier file named in system config was reported healthy"
fi
jq -e 'any(.checks[]; .id == "model-tiers" and .status == "FAIL")' "$tmp/system-tiers.json" >/dev/null ||
  fail "a model-tier key in system config was not checked"

# Global override findings describe file presence and content, not effective
# project guidance. An empty override is skipped; a nonempty one shadows AGENTS.md.
mkdir -p "$test_home/.codex"
: >"$test_home/.codex/AGENTS.override.md"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/empty-override.json" ||
  fail "empty global override made doctor fail"
jq -e 'any(.checks[]; .id == "codex-global-guidance" and .status == "PASS" and (.detail | contains("empty and skipped")))' \
  "$tmp/empty-override.json" >/dev/null || fail "empty override was not reported as skipped"
printf '%s\n' 'temporary guidance' >"$test_home/.codex/AGENTS.override.md"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/nonempty-override.json" ||
  fail "nonempty global override made doctor fail"
jq -e 'any(.checks[]; .id == "codex-global-guidance" and .status == "REVIEW" and
  (.detail | contains("AGENTS.override.md is nonempty")) and (.detail | contains("AGENTS.md")))' \
  "$tmp/nonempty-override.json" >/dev/null || fail "nonempty override did not name shadowed guidance"
rm "$test_home/.codex/AGENTS.override.md"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/absent-override.json" ||
  fail "absent global override made doctor fail"
jq -e 'any(.checks[]; .id == "codex-global-guidance" and (.detail | contains("is absent")))' \
  "$tmp/absent-override.json" >/dev/null || fail "absent override was not reported"

# The default subagent model and effort come from config.toml's [agents]
# table (#533). They never fail; a file that cannot be read is not verified,
# not reported as unset.
defaults_of() { jq -r '.checks[] | select(.id == "codex-subagent-defaults") | .status + " " + .detail' "$tmp/subagent-defaults.json"; }
# Without Python 3.11 the finding says what clears it, and that it only reports (#815).
python_remedy="install Python 3.11 or later to report them; this check only reports, so doctor does not fail on it"
remedy_of() { jq -r '.checks[] | select(.id == "codex-subagent-defaults") | .remediation' "$tmp/subagent-defaults.json"; }
codex_config="$test_home/.codex/config.toml"
[[ ! -e "$codex_config" ]] || cp -p "$codex_config" "$tmp/config.toml.saved"
# Run the real embedded Python with only tomllib made unavailable. A shim
# that merely returned an exit code would never exercise the ImportError path.
python_bin="$(command -v python3)"
mkdir -p "$tmp/no-tomllib/bin" "$tmp/no-tomllib/modules"
printf '%s\n' 'raise ImportError("tomllib is unavailable in this test")' >"$tmp/no-tomllib/modules/tomllib.py"
cat >"$tmp/no-tomllib/bin/python3" <<'SH'
#!/bin/bash
exec "$DOCTOR_TEST_PYTHON" "$@"
SH
chmod +x "$tmp/no-tomllib/bin/python3"
printf '%s\n' '[agents]' 'default_subagent_model = "configured-model"' >"$codex_config"
HOME="$test_home" PATH="$tmp/no-tomllib/bin:$PATH" PYTHONPATH="$tmp/no-tomllib/modules" \
  DOCTOR_TEST_PYTHON="$python_bin" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" || true
[[ "$(defaults_of)" == "NOT_VERIFIED this python3 has no tomllib, which needs Python 3.11 or later; default subagent model and effort not reported" ]] ||
  fail "no-tomllib fallback did not report NOT_VERIFIED: $(defaults_of)"
[[ "$(remedy_of)" == "$python_remedy" ]] ||
  fail "no-tomllib fallback did not say what clears it: $(remedy_of)"

# Keep doctor's shell dependencies available while leaving python3 off PATH.
mkdir -p "$tmp/no-python"
for dependency in awk basename bash cat chmod cmp cp cut date diff dirname find git grep head jq ln mkdir mktemp mv perl readlink rm sed sh shasum sha256sum sleep sort tail tar tr uniq wc xargs; do
  dependency_bin="$(command -v "$dependency" || true)"
  [[ -z "$dependency_bin" ]] || ln -s "$dependency_bin" "$tmp/no-python/$dependency"
done
if PATH="$tmp/no-python" command -v python3 >/dev/null 2>&1; then
  fail "no-python3 fallback fixture still finds python3"
fi
HOME="$test_home" PATH="$tmp/no-python" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" || true
[[ "$(defaults_of)" == "NOT_VERIFIED python3 is not available to read $codex_config; default subagent model and effort not reported" ]] ||
  fail "no-python3 fallback did not report NOT_VERIFIED: $(defaults_of)"
[[ "$(remedy_of)" == "$python_remedy" ]] ||
  fail "no-python3 fallback did not say what clears it: $(remedy_of)"

if python3 -c 'import tomllib' 2>/dev/null; then
  rm -f "$codex_config"
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" ||
    fail "a Codex home without config.toml made doctor fail"
  [[ "$(defaults_of)" == "PASS no config.toml at $codex_config, so no default subagent model or effort is set" ]] ||
    fail "an absent config.toml was not reported as setting no default: $(defaults_of)"
  printf '%s\n' 'model = "gpt-6.1-sol"' '[agents]' 'default_subagent_model = "gpt-6-luna"' \
    'default_subagent_reasoning_effort = "medium"' >"$codex_config"
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" ||
    fail "a configured default subagent model made doctor fail"
  [[ "$(defaults_of)" == "PASS default subagent model=gpt-6-luna, effort=medium in $codex_config"* ]] ||
    fail "the configured default subagent model and effort were not reported: $(defaults_of)"
  printf '%s\n' 'model = "gpt-6.1-sol"' >"$codex_config"
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" || true
  [[ "$(defaults_of)" == "PASS default subagent model=unset, effort=unset in $codex_config"* ]] ||
    fail "a config.toml without [agents] was not reported as unset: $(defaults_of)"
  printf '%s\n' '[agents' >"$codex_config"
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" ||
    fail "a malformed config.toml made doctor fail"
  [[ "$(defaults_of)" == "NOT_VERIFIED $codex_config could not be read (TOMLDecodeError)"* ]] ||
    fail "a malformed config.toml was not marked not verified: $(defaults_of)"
  printf '\377' >"$codex_config"
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" ||
    fail "an invalid-UTF-8 config.toml made doctor fail"
  [[ "$(defaults_of)" == "NOT_VERIFIED $codex_config could not be read (UnicodeDecodeError)"* ]] ||
    fail "invalid-UTF-8 config.toml did not name UnicodeDecodeError: $(defaults_of)"
  if [[ "$(id -u)" != 0 ]]; then
    printf '%s\n' '[agents]' 'default_subagent_model = "gpt-6-luna"' >"$codex_config"
    chmod 000 "$codex_config"
    HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/subagent-defaults.json" || true
    chmod 600 "$codex_config"
    [[ "$(defaults_of)" == "NOT_VERIFIED $codex_config could not be read (PermissionError)"* ]] ||
      fail "an unreadable config.toml was reported instead of not verified: $(defaults_of)"
  fi
else
  echo "doctor test: skipped the config.toml cases, python3 has no tomllib" >&2
fi
rm -f "$codex_config"
[[ ! -e "$tmp/config.toml.saved" ]] || cp -p "$tmp/config.toml.saved" "$codex_config"

# An explicit selection with no catalogue must yield structured FAIL checks.
git config --global llmctx.skillBundle core
HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/no-bundles.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "claude-skills") | select(.status == "FAIL")' \
  "$tmp/no-bundles.json" >/dev/null || fail "missing bundle catalogue did not produce a structured target failure"
git config --global --unset llmctx.skillBundle

# Scope and source must come from the accounts actually checked, including Codex.
printf '%s\n' 'default|codebase-design' 'core|codebase-design' 'metered|example-vendor' >"$copy/skills/bundles.conf"
git config --global --add llmctx.claudeAccount "1=$test_home/.claude-one"
git config --global llmctx.skillBundle.claude.default.value typo
git config --global llmctx.skillBundle.claude.1.value core
HOME="$test_home" "$copy/bin/skills-install.sh" --account 1 >/dev/null || fail "numeric account install failed"
HOME="$test_home" "$copy/bin/doctor.sh" --json --account 1 >"$tmp/scoped-bundle.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "skill-bundle" and .status == "PASS" and
  (.detail | contains("claude/1=")) and (.detail | contains("llmctx.skillBundle.claude.1.value")) and
  (.detail | contains("typo") | not)) and all(.checks[]; (.id | startswith("codex-skills")) | not)' \
  "$tmp/scoped-bundle.json" >/dev/null || fail "bundle summary escaped selected account scope"
HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/bad-default.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "skill-bundle" and .status == "FAIL" and
  (.detail | contains("llmctx.skillBundle.claude.default.value")))' "$tmp/bad-default.json" >/dev/null || fail "summary lost responsible key"
git config --global --unset llmctx.skillBundle.claude.default.value
git config --global --unset llmctx.skillBundle.claude.1.value
git config --global --unset-all llmctx.claudeAccount
git config --global llmctx.skillBundle.codex.default.value metered
HOME="$test_home" "$copy/bin/skills-install.sh" >/dev/null
HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/provider-bundles.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "skill-bundle" and .status == "PASS" and
  (.detail | contains("claude/default=")) and (.detail | contains("codex/default=")) and
  (.detail | contains("llmctx.skillBundle.codex.default.value")))' "$tmp/provider-bundles.json" >/dev/null || fail "summary omitted Codex selection"
# Empty and newline-bearing config values must produce structured failures.
for invalid_bundle in '' $'default\n' $'default\n\n'; do
  git config --global llmctx.skillBundle.codex.default.value "$invalid_bundle"
  HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/empty-bundle.json" 2>/dev/null || true
  jq -e 'any(.checks[]; .id == "skill-bundle" and .status == "FAIL" and
  (.detail | contains("llmctx.skillBundle.codex.default.value")))' "$tmp/empty-bundle.json" >/dev/null || fail "invalid selection was accepted or truncated doctor JSON"
done
git config --global --unset llmctx.skillBundle.codex.default.value

# An old broad install and an explicitly metered install are both extras after
# returning to the narrow default. Unmanaged neighbours remain outside scope.
mkdir -p "$copy/skills/broad-extra"
printf '%s\n' '# Broad extra' >"$copy/skills/broad-extra/SKILL.md"
for install_mode in copy dev; do
  mode_args=(--bundle default)
  [[ "$install_mode" != dev ]] || mode_args+=(--dev)
  for old_bundle in all metered; do
    HOME="$test_home" "$copy/bin/skills-install.sh" "${mode_args[@]}" --bundle "$old_bundle" >/dev/null
    extra=example-vendor
    [[ "$old_bundle" != all ]] || extra=broad-extra
    mkdir -p "$test_home/.claude/skills/local"
    printf '%s\n' keep >"$test_home/.claude/skills/local/note"
    HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/extras.json" 2>/dev/null || true
    jq -e --arg extra "$extra" 'any(.checks[]; .id == "claude-skills" and .status == "FAIL" and
      (.detail | contains($extra)) and (.detail | contains("local") | not))' "$tmp/extras.json" >/dev/null || fail "extra managed $old_bundle skills passed in $install_mode mode"
    HOME="$test_home" "$copy/bin/skills-install.sh" "${mode_args[@]}" >/dev/null
    [[ "$(cat "$test_home/.claude/skills/local/note")" == keep ]] || fail "unmanaged content changed"
    HOME="$test_home" "$copy/bin/doctor.sh" --json >"$tmp/no-extras.json" 2>/dev/null || true
    jq -e 'any(.checks[]; .id == "claude-skills" and .status == "PASS")' "$tmp/no-extras.json" >/dev/null || fail "unmanaged neighbour failed skills check"
  done
done
# Restore the original compatibility fixture for the remaining doctor checks.
rm "$copy/skills/bundles.conf" "$copy/skills/broad-extra/SKILL.md"
rmdir "$copy/skills/broad-extra"
HOME="$test_home" "$copy/install.sh" >/dev/null

# #174: doctor judges the checkout it runs from. It names that checkout, and
# says plainly when it is not the runtime the accounts were installed from, so
# a FAIL from a worktree is not taken as the machine's health. The judged
# checkout is reported resolved (macOS's /var is /private/var); the installed
# runtime as the adapters name it.
jq -e --arg real "$(cd "$copy" && pwd -P)" --arg src "$copy" '.checkout == $real and .installedRuntime == $src and
  any(.checks[]; .id == "checkout" and .status == "PASS" and (.detail | contains("the installed runtime")))' \
  "$tmp/healthy.json" >/dev/null ||
  fail "doctor did not name the installed checkout it judged: $(jq -c '{checkout, installedRuntime, check: (.checks[] | select(.id == "checkout"))}' "$tmp/healthy.json")"
other="$tmp/other-checkout"
mkdir -p "$other"
tar -C "$copy" -cf - . | tar -C "$other" -xf -
HOME="$test_home" "$other/bin/agent-harness" doctor --json >"$tmp/other.json" 2>/dev/null || true
jq -e --arg other "$(cd "$other" && pwd -P)" --arg src "$copy" '.checkout == $other and .installedRuntime == $src and
  any(.checks[]; .id == "checkout" and (.detail | contains("NOT the installed runtime")) and
    (.remediation | contains($src + "/bin/llmctx doctor")))' \
  "$tmp/other.json" >/dev/null || fail "doctor from another checkout did not say it is not the installed runtime"
HOME="$test_home" "$other/bin/agent-harness" doctor >"$tmp/other.txt" 2>/dev/null || true
grep -q "^Result: .*not the installed runtime $copy" "$tmp/other.txt" ||
  fail "the Result line from another checkout does not name the installed runtime: $(tail -1 "$tmp/other.txt")"

stale_repo="$tmp/stale-project"
mkdir -p "$stale_repo"
git -C "$stale_repo" init -q
HOME="$test_home" "$copy/bin/install-git-hooks.sh" "$stale_repo" >/dev/null
printf '%s\n' '# stale managed guard' >>"$stale_repo/.git/hooks/pre-commit"
git config --global --add llmctx.repo "$stale_repo"
HOME="$test_home" "$copy/bin/agent-harness" repo diff "$stale_repo" --json >"$tmp/stale-project.json" 2>/dev/null || true
jq -e 'any(.findings[]; .id == "git-hook" and .status == "STALE")' "$tmp/stale-project.json" >/dev/null ||
  fail "scope fixture did not contain a stale repository guard"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/limited-scope.json" ||
  fail "doctor unexpectedly widened into an estate audit"
jq -e '.healthy and .estateChecked == false' "$tmp/limited-scope.json" >/dev/null ||
  fail "doctor confused installation health with estate coverage"
HOME="$test_home" "$copy/bin/agent-harness" doctor >"$tmp/limited-scope.txt"
grep -q '^Result: healthy (installation and accounts; estate not checked)$' "$tmp/limited-scope.txt" ||
  fail "text health did not disclose the unchecked estate"
HOME="$test_home" "$copy/bin/agent-harness" doctor --quiet || fail "quiet check failed"
[[ -z "$(HOME="$test_home" "$copy/bin/agent-harness" doctor --quiet)" ]] || fail "quiet check produced output"

# --- an unmanaged hook in an account's hooks directory (#52) -----------------
#
# The directory is installed into and never pruned, on purpose, so a hook
# written by hand survives a reinstall. Nothing used to SAY one was there:
# this machine carried two predecessors for months, one of them still
# registered and running beside its managed successor, while doctor reported
# healthy. It reports and never prunes, and a deliberate script is declared.
hooks_dir="$test_home/.claude/hooks"
printf '%s\n' '#!/bin/sh' 'exit 0' >"$hooks_dir/left-over-guard.sh"
chmod +x "$hooks_dir/left-over-guard.sh"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/hook-unreg.json" 2>/dev/null || true
jq -e '.healthy == false and any(.checks[]; .id == "claude-hooks" and .status == "FAIL"
  and (.detail | contains("left-over-guard.sh")) and (.detail | contains("registered nowhere")))' \
  "$tmp/hook-unreg.json" >/dev/null ||
  fail "an unmanaged hook was not reported: $(jq -c '[.checks[] | select(.id == "claude-hooks")]' "$tmp/hook-unreg.json")"
[[ -f "$hooks_dir/left-over-guard.sh" ]] || fail "doctor deleted an unmanaged hook; it must only report"

# Still registered in settings is a second enforcer, not clutter, and is said
# differently -- that is the state that ran on every Edit, Write and Bash call.
settings_tmp="$tmp/settings-with-leftover.json"
jq '.hooks.PreToolUse += [{"matcher":"Bash","hooks":[{"type":"command","command":"$HOME/.claude/hooks/left-over-guard.sh"}]}]' \
  "$test_home/.claude/settings.json" >"$settings_tmp"
cp "$settings_tmp" "$test_home/.claude/settings.json"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/hook-reg.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-hooks" and .status == "FAIL"
  and (.detail | contains("STILL REGISTERED")) and (.detail | contains("left-over-guard.sh")))' \
  "$tmp/hook-reg.json" >/dev/null ||
  fail "a registered unmanaged hook was not distinguished: $(jq -c '[.checks[] | select(.id == "claude-hooks")]' "$tmp/hook-reg.json")"

# Declared deliberate: the same idiom as llmctx.repo, so this does not become
# a check a mature machine must learn to ignore.
git config --global --add llmctx.accountHook left-over-guard.sh
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/hook-ok.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-hooks" and .status == "PASS")' "$tmp/hook-ok.json" >/dev/null ||
  fail "a declared hook was still reported: $(jq -c '[.checks[] | select(.id == "claude-hooks")]' "$tmp/hook-ok.json")"
git config --global --unset-all llmctx.accountHook
rm -f "$hooks_dir/left-over-guard.sh"
# The settings entry goes too. Left behind it is a registration with no file,
# which the check reports in its own right -- correctly, and it would mask
# every assertion after this one.
jq 'del(.hooks.PreToolUse[] | select(.hooks[].command | test("left-over-guard")))' \
  "$test_home/.claude/settings.json" >"$tmp/s0.json"
cp "$tmp/s0.json" "$test_home/.claude/settings.json"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/hook-gone.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-hooks" and .status == "PASS")' "$tmp/hook-gone.json" >/dev/null ||
  fail "removing both the script and its entry did not clear the check: $(jq -c '[.checks[] | select(.id == "claude-hooks")]' "$tmp/hook-gone.json")"

# --- what the review of this change found ---------------------------------
#
# A registered hook with NO .sh extension was invisible: the walk globbed
# *.sh, which is what both of the predecessors that motivated this happened
# to be called, so the check passed on the exact state it exists to catch.
# The walk now takes every file, and the settings are read from the other
# side too, so a registration into this directory is caught whatever its
# name.
hook_settings() { # <jq filter> -- rewrite the account's settings.json
  jq "$1" "$test_home/.claude/settings.json" >"$tmp/s.json"
  cp "$tmp/s.json" "$test_home/.claude/settings.json"
}
hook_check() { # -> the claude-hooks check as compact JSON
  HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/h.json" 2>/dev/null || true
  jq -c '[.checks[] | select(.id == "claude-hooks")][0]' "$tmp/h.json"
}
printf '%s\n' '#!/bin/sh' 'exit 0' >"$hooks_dir/no-extension"
chmod +x "$hooks_dir/no-extension"
hook_settings '.hooks.PreToolUse += [{"matcher":"Bash","hooks":[{"type":"command","command":"$HOME/.claude/hooks/no-extension"}]}]'
r="$(hook_check)"
[[ "$(jq -r .status <<<"$r")" == FAIL && "$(jq -r .detail <<<"$r")" == *"STILL REGISTERED"*"no-extension"* ]] ||
  fail "a registered hook with no .sh extension was not reported: $r"
hook_settings 'del(.hooks.PreToolUse[] | select(.hooks[].command | test("no-extension")))'
# ...and the same file with no registration at all, which only the directory
# walk can see. Without this the widened glob is not pinned: the registered
# case above is caught from the settings side whatever the walk globs.
r="$(hook_check)"
[[ "$(jq -r .detail <<<"$r")" == *"registered nowhere"*"no-extension"* ]] ||
  fail "an unregistered hook with no .sh extension was not reported: $r"
rm -f "$hooks_dir/no-extension"
r="$(hook_check)"
[[ "$(jq -r .status <<<"$r")" == PASS ]] || fail "removing it did not clear the check: $r"

# A command may be an ARRAY. The old filter's split() errored on one, silently,
# so a hook that WAS registered read as "registered nowhere" -- the lesser
# remediation for the more dangerous state.
printf '%s\n' '#!/bin/sh' 'exit 0' >"$hooks_dir/array-form.sh"
hook_settings '.hooks.PreToolUse += [{"matcher":"Bash","hooks":[{"type":"command","command":["$HOME/.claude/hooks/array-form.sh","--flag"]}]}]'
r="$(hook_check)"
[[ "$(jq -r .detail <<<"$r")" == *"STILL REGISTERED"*"array-form.sh"* ]] ||
  fail "an array-form command did not count as a registration: $r"
hook_settings 'del(.hooks.PreToolUse[] | select(.hooks[].command | if type == "array" then any(test("array-form")) else test("array-form") end))'
rm -f "$hooks_dir/array-form.sh"

# The reference test is by PATH, not basename. A settings entry naming a
# same-named script in another directory does not make this one a second
# enforcer, and saying it does gives the wrong remediation.
printf '%s\n' '#!/bin/sh' 'exit 0' >"$hooks_dir/samename.sh"
hook_settings '.hooks.PreToolUse += [{"matcher":"Bash","hooks":[{"type":"command","command":"/elsewhere/entirely/samename.sh"}]}]'
r="$(hook_check)"
[[ "$(jq -r .detail <<<"$r")" == *"registered nowhere"*"samename.sh"* ]] ||
  fail "a same-named script elsewhere was conflated with this one: $r"
hook_settings 'del(.hooks.PreToolUse[] | select(.hooks[].command | if type == "array" then any(test("samename")) else test("samename") end))'
rm -f "$hooks_dir/samename.sh"

# A registration into this directory whose FILE IS GONE is a hook that fails
# every call it was meant to guard, and the directory walk cannot see it.
hook_settings '.hooks.PreToolUse += [{"matcher":"Bash","hooks":[{"type":"command","command":"$HOME/.claude/hooks/vanished.sh"}]}]'
r="$(hook_check)"
[[ "$(jq -r .detail <<<"$r")" == *"registered but MISSING"*"vanished.sh"* ]] ||
  fail "a registration with no file was not reported: $r"
hook_settings 'del(.hooks.PreToolUse[] | select(.hooks[].command | if type == "array" then any(test("vanished")) else test("vanished") end))'

# A directory that happens to end in .sh is not a script.
mkdir -p "$hooks_dir/notascript.sh"
r="$(hook_check)"
[[ "$(jq -r .detail <<<"$r")" != *notascript* ]] || fail "a directory was reported as a hook: $r"
rmdir "$hooks_dir/notascript.sh"

# The opt-out is declarable PER ACCOUNT as well as globally: each account's
# hooks/ is its own, and a global-only list would couple them.
printf '%s\n' '#!/bin/sh' 'exit 0' >"$hooks_dir/mine.sh"
git config --global --add llmctx.accountHook.default mine.sh
r="$(hook_check)"
[[ "$(jq -r .status <<<"$r")" == PASS ]] || fail "a per-account declaration was ignored: $r"
git config --global --unset-all llmctx.accountHook.default
r="$(hook_check)"
[[ "$(jq -r .status <<<"$r")" == FAIL ]] || fail "removing the declaration did not restore the report: $r"
rm -f "$hooks_dir/mine.sh"

# The managed libraries are managed, not unmanaged: llmctx-<name>.sh is ours
# when bin/lib/<name>.sh exists, derived rather than listed so it cannot drift.
[[ -f "$hooks_dir/llmctx-policy.sh" ]] || fail "test setup: the policy library was not installed"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/hook-clean.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-hooks" and .status == "PASS" and .detail == "no unmanaged hooks")' \
  "$tmp/hook-clean.json" >/dev/null ||
  fail "a clean hooks directory did not pass: $(jq -c '[.checks[] | select(.id == "claude-hooks")]' "$tmp/hook-clean.json")"

# An unresolved @import is SILENT in a session: the rules simply do not load.
# The installed file is byte-identical to a correct render, because render_claude
# names these paths without ever reading them.
#
# adapters FAILs here too, now that --check runs the same scan -- it did not
# before, and that gap under --account is what justified this check. What
# adapters still cannot do is say WHICH path died: its detail is "missing or
# stale" and its remedy is install.sh. So the assertion is on the filename, not
# on being the only witness.
mv "$copy/rules/handoff-and-briefs.md" "$tmp/handoff-and-briefs.md"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --json --account default >"$tmp/imports.json"; then
  fail "an unresolvable @import target was reported healthy"
fi
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "FAIL" and (.detail | contains("handoff-and-briefs.md")))' \
  "$tmp/imports.json" >/dev/null || fail "the dead @import target was not named"
jq -e 'any(.checks[]; .id == "adapters" and (.detail | contains("handoff-and-briefs.md"))) | not' \
  "$tmp/imports.json" >/dev/null || fail "adapters named the dead path, so this check adds nothing"
mv "$tmp/handoff-and-briefs.md" "$copy/rules/handoff-and-briefs.md"

# The hand-edited row of the table in #30. Any hand edit is also adapter drift,
# so assert on this check's id alone, never on all(.checks[]; ...).
printf '@%s\n' "$copy/rules/typo-does-not-exist.md" >>"$test_home/.claude/CLAUDE.md"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/imports-typo.json"; then
  fail "a hand-edited dead @import line was reported healthy"
fi
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "FAIL")' \
  "$tmp/imports-typo.json" >/dev/null || fail "a typo'd @ line was not reported"
HOME="$test_home" "$copy/install.sh" >/dev/null

# Claude Code does not expand shell variables, so this form is reported as a
# visible skip rather than asserted broken -- the only way decision (c) in #30
# is observable.
# Appending the line is adapter drift too, so doctor exits non-zero either way;
# the claim under test is this check's verdict, not the overall exit.
printf '@$HOME/nope.md\n' >>"$test_home/.claude/CLAUDE.md"
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/imports-unsupported.json" || true
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "PASS" and (.detail | contains("skipped")))' \
  "$tmp/imports-unsupported.json" >/dev/null || fail "the unsupported path form was not reported as a skip"
HOME="$test_home" "$copy/install.sh" >/dev/null

# A checkout path containing a space used to make EVERY import "unsupported",
# so the check reported PASS having verified nothing and #30's own headline
# scenario stayed invisible. Nothing else in tests/ uses a space-bearing path,
# and CI installs under mktemp -d, so this was invisible to the whole suite.
spaced="$tmp/My Source Dir"
mkdir -p "$spaced"
tar -C "$copy" -cf - . | tar -C "$spaced" -xf -
git -C "$spaced" init -q .
spaced_home="$tmp/home-spaced"
mkdir -p "$spaced_home"
HOME="$spaced_home" "$spaced/install.sh" >/dev/null
HOME="$spaced_home" "$spaced/bin/agent-harness" doctor --json >"$tmp/spaced-ok.json" ||
  fail "a space-bearing checkout was reported unhealthy"
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "PASS" and (.detail | startswith("3 direct")))' \
  "$tmp/spaced-ok.json" >/dev/null ||
  fail "imports under a space-bearing path were not actually checked"

mv "$spaced/rules/handoff-and-briefs.md" "$tmp/spaced-stash.md"
if HOME="$spaced_home" "$spaced/bin/agent-harness" doctor --json --account default >"$tmp/spaced-dead.json"; then
  fail "a dead @import under a space-bearing path was reported healthy"
fi
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "FAIL" and (.detail | contains("handoff-and-briefs.md")))' \
  "$tmp/spaced-dead.json" >/dev/null ||
  fail "the dead target under a space-bearing path was not named"
mv "$tmp/spaced-stash.md" "$spaced/rules/handoff-and-briefs.md"

# "direct" is the one-level limit disclosing itself on the line a reader trusts.
# Pinning the word stops the wording quietly becoming a claim of completeness.
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/imports-ok.json" ||
  fail "a correct install was reported unhealthy by the import check"
jq -e 'any(.checks[]; .id == "claude-imports" and .status == "PASS" and (.detail | contains("direct")))' \
  "$tmp/imports-ok.json" >/dev/null || fail "resolving imports were not reported as direct-only"

HOME="$test_home" "$copy/bin/agent-harness" skills install --dev >/dev/null
HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/development.json" ||
  fail "development skill install was reported unhealthy"
jq -e 'all(.checks[] | select(.id == "claude-skills" or .id == "codex-skills"); .detail | contains("development links"))' \
  "$tmp/development.json" >/dev/null || fail "development mode was not identified"
HOME="$test_home" "$copy/bin/agent-harness" skills install >/dev/null

rm -rf "$test_home/.claude/skills/codebase-design"
ln -s "$copy/skills/codebase-design" "$test_home/.claude/skills/codebase-design"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/mixed.json"; then
  fail "mixed skill modes were reported healthy"
fi
jq -e 'any(.checks[]; .id == "claude-skills" and (.detail | contains("mix copy and development")))' \
  "$tmp/mixed.json" >/dev/null || fail "mixed skill modes were not identified"
HOME="$test_home" "$copy/bin/agent-harness" skills install >/dev/null

printf '\nlocal skill drift\n' >>"$test_home/.claude/skills/codebase-design/SKILL.md"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --json >"$tmp/skill-drift.json"; then
  fail "skill drift was reported healthy"
fi
jq -e 'any(.checks[]; .id == "claude-skills" and .status == "FAIL")' "$tmp/skill-drift.json" >/dev/null ||
  fail "skill drift was not identified"
HOME="$test_home" "$copy/bin/agent-harness" skills install >/dev/null

printf '\nlocal drift\n' >>"$test_home/.codex/AGENTS.md"
if HOME="$test_home" "$copy/bin/agent-harness" doctor --quiet; then
  fail "adapter drift was reported healthy"
fi

if HOME="$test_home" "$copy/bin/agent-harness" doctor --json --quiet >/dev/null 2>&1; then
  fail "conflicting output modes were accepted"
fi

# A narrowed bundle must not read as a broken install. Counting the whole
# catalogue made doctor list every deliberately absent skill as needing
# attention while skill-bundle passed alongside it saying the opposite.
nb_home="$tmp/narrowed-home"
mkdir -p "$nb_home"
git config --global llmctx.skillBundle core
HOME="$nb_home" "$SRC/bin/skills-install.sh" >/dev/null 2>&1 ||
  fail "narrowed install failed"
HOME="$nb_home" "$SRC/bin/doctor.sh" --json >"$tmp/narrowed.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "claude-skills") | select(.status == "PASS")' \
  "$tmp/narrowed.json" >/dev/null ||
  fail "a narrowed bundle reported the skill set as broken"

# An account with its own bundle is judged against that bundle, not the global.
git config --global --add llmctx.claudeAccount "acme=$nb_home/.claude-acme"
git config --global llmctx.skillBundle.claude.acme.value fintech
HOME="$nb_home" "$SRC/bin/skills-install.sh" >/dev/null 2>&1 ||
  fail "per-account install failed"
HOME="$nb_home" "$SRC/bin/doctor.sh" --json >"$tmp/per-account.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "claude-skills[acme]") | select(.status == "PASS")' \
  "$tmp/per-account.json" >/dev/null ||
  fail "an account bundle was judged against the global bundle"
jq -e '.checks[] | select(.id == "skill-bundle") | .detail | contains("acme")' \
  "$tmp/per-account.json" >/dev/null ||
  fail "skill-bundle did not report the per-account override"

# Invalid Codex-only selections must fail their account check even when all
# Claude selections remain valid.
HOME="$nb_home" "$copy/bin/agent-harness" account add --provider codex acme "$nb_home/.codex-acme" >/dev/null
git config --global llmctx.skillBundle.codex.acme.value nope
HOME="$nb_home" "$SRC/bin/doctor.sh" --json >"$tmp/invalid-codex-bundle.json" 2>/dev/null || true
jq -e '.checks[] | select(.id == "codex-skills[acme]") | select(.status == "FAIL") | .detail | contains("unknown bundle") and contains("nope")' \
  "$tmp/invalid-codex-bundle.json" >/dev/null || fail "invalid Codex bundle was not reported on its account check"
git config --global --unset llmctx.skillBundle.codex.acme.value
HOME="$nb_home" "$copy/bin/agent-harness" account remove --provider codex acme >/dev/null

# The model and login checks read account files, not the skills catalogue, so
# the runs from here on use the trimmed copy. Model and effort are reported per
# account and never fail: they are machine-local. Two accounts that differ are
# named, and stay healthy.
model_of() { jq -r --arg id "$1" '.checks[] | select(.id == $id) | .status + " " + .detail' "$tmp/models.json"; }
mkdir -p "$nb_home/.claude" "$nb_home/.claude-acme"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of claude-model)" == "PASS no settings.json at $nb_home/.claude/settings.json, so it declares no model or effort; what a session runs is not verified" ]] ||
  fail "an account without settings.json was not reported as setting nothing: $(model_of claude-model)"
# Two accounts without a file agree without being said to have files (#647).
[[ "$(model_of claude-model-agreement)" == "PASS 2 accounts have no settings.json, so none declares a model or effort" ]] ||
  fail "accounts without settings.json were reported as having files that agree: $(model_of claude-model-agreement)"
printf '%s\n' '{"model":"opus","effortLevel":"high"}' >"$nb_home/.claude/settings.json"
printf '%s\n' '{"model":"sonnet","availableModels":["opus","sonnet"],"maxEffortLevel":"high"}' \
  >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of claude-model)" == "PASS $nb_home/.claude/settings.json declares model=opus, effort=high, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=unset, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "the default account's model was not reported: $(model_of claude-model)"
[[ "$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=sonnet, effort=unset, allowed=opus,sonnet, max effort=high, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=unset, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "a second account's model and ceiling were not reported: $(model_of 'claude-model[acme]')"
[[ "$(model_of claude-model-agreement)" == "PASS the accounts' settings files differ, which may be deliberate: default declares model=opus"*"; acme declares model=sonnet"* ]] ||
  fail "differing accounts were not named: $(model_of claude-model-agreement)"
printf '%s\n' '{"model":"opus","effortLevel":"high"}' >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of claude-model-agreement)" == "PASS 2 accounts' settings files declare the same model and effort" ]] ||
  fail "matching accounts were not reported as agreeing: $(model_of claude-model-agreement)"
# Each line names its own file, and the agreement compares only what the files
# declare, so identical declarations in two locations still agree (#647).
[[ "$(model_of claude-model)" == "PASS $nb_home/.claude/settings.json declares model=opus"* &&
"$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=opus"* ]] ||
  fail "matching accounts did not each name their own settings file: $(model_of claude-model) / $(model_of 'claude-model[acme]')"
# A model chosen in the launching shell is not what the file declares: it neither
# replaces the inspected value nor appears as what a session runs (#647).
CLAUDE_CODE_SUBAGENT_MODEL=haiku CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1 CLAUDE_CODE_SUBAGENT_EFFORT=low ANTHROPIC_MODEL=haiku ANTHROPIC_SMALL_FAST_MODEL=haiku \
  HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of claude-model)" == "PASS $nb_home/.claude/settings.json declares model=opus, effort=high, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=unset, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "an ambient model variable changed the inspected declaration: $(model_of claude-model)"
[[ "$(model_of claude-model-agreement)" == "PASS 2 accounts' settings files declare the same model and effort" ]] ||
  fail "an ambient model variable changed the account comparison: $(model_of claude-model-agreement)"
jq -e '[.checks[] | select(.id | startswith("claude-model")) | .detail | contains("haiku")] | any | not' \
  "$tmp/models.json" >/dev/null ||
  fail "an ambient model variable reached the model report"
HOME="$nb_home" "$copy/bin/doctor.sh" --account acme --json >"$tmp/models.json" 2>/dev/null || true
[[ -z "$(model_of claude-model-agreement)" ]] || fail "a single-account run compared accounts"
# A value holding a newline is one account, not two, and stays on one line.
printf '%s\n' '{"model":"a\nb;c\td"}' >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --account acme --json >"$tmp/models.json" 2>/dev/null || true
[[ -z "$(model_of claude-model-agreement)" ]] || fail "a newline in a model value was counted as a second account"
[[ "$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=a b;c d, effort=unset, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=unset, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "control characters in a model value reached the report: $(model_of 'claude-model[acme]')"
# The default model for a subagent launched without a role is the account's
# CLAUDE_CODE_SUBAGENT_MODEL (#533); an env that is not an object sets none.
printf '%s\n' '{"model":"opus","env":{"CLAUDE_CODE_SUBAGENT_MODEL":"sonnet"}}' >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --account acme --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=opus, effort=unset, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=sonnet, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "the account's default subagent model was not reported: $(model_of 'claude-model[acme]')"
# CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1 makes that default replace a role's pin and
# its inherit, the merge-gating reviewer's included (#568), so it is reported too,
# as the file spells it. So is CLAUDE_CODE_SUBAGENT_EFFORT, as declared only: its
# effect on a subagent could not be observed (#568).
printf '%s\n' '{"env":{"CLAUDE_CODE_SUBAGENT_MODEL":"opus","CLAUDE_CODE_SUBAGENT_MODEL_FORCE":"1","CLAUDE_CODE_SUBAGENT_EFFORT":"low"}}' >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --account acme --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=unset, effort=unset, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=opus, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=1, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=low; what a session runs is not verified" ]] ||
  fail "the account's forced subagent model was not reported: $(model_of 'claude-model[acme]')"
printf '%s\n' '{"env":"sonnet"}' >"$nb_home/.claude-acme/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --account acme --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of 'claude-model[acme]')" == "PASS $nb_home/.claude-acme/settings.json declares model=unset, effort=unset, allowed=any, max effort=none, subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)=unset, forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)=unset, subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)=unset; what a session runs is not verified" ]] ||
  fail "an env that is not an object was read as setting a subagent model: $(model_of 'claude-model[acme]')"
# Settings that could not be read are never compared: two empty files are not a
# difference and two broken ones are not an agreement.
for unreadable in '' '{bad' '[]' '{} {}'; do
  printf '%s' "$unreadable" >"$nb_home/.claude/settings.json"
  printf '%s' "$unreadable" >"$nb_home/.claude-acme/settings.json"
  HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
  [[ "$(model_of claude-model)" == "PASS $nb_home/.claude/settings.json could not be read as one JSON object; model not reported" ]] ||
    fail "unreadable settings ($unreadable) were reported as a setting: $(model_of claude-model)"
  [[ "$(model_of claude-model-agreement)" == "PASS accounts not compared: settings.json could not be read for default, acme" ]] ||
    fail "unreadable settings ($unreadable) were compared: $(model_of claude-model-agreement)"
done
printf '%s\n' '{"model":"opus"}' >"$nb_home/.claude/settings.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/models.json" 2>/dev/null || true
[[ "$(model_of claude-model-agreement)" == "PASS accounts not compared: settings.json could not be read for acme" ]] ||
  fail "one unreadable account was still compared: $(model_of claude-model-agreement)"
rm -f "$nb_home/.claude/settings.json" "$nb_home/.claude-acme/settings.json"

# Separate account directories must not silently carry the same recorded login.
# Only synthetic oauthAccount metadata is used; doctor never calls auth commands.
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-one"}}' >"$nb_home/.claude.json"
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-one"}}' >"$nb_home/.claude-acme/.claude.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/logins.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-logins" and .status == "FAIL"
  and (.detail | contains("default")) and (.detail | contains("acme"))
  and (.detail | contains("org-one"))
  and (.remediation | contains("CLAUDE_CONFIG_DIR"))
  and (.remediation | contains("claude auth status"))
  and (.remediation | contains("claude auth logout"))
  and (.remediation | contains("claude auth login")))' "$tmp/logins.json" >/dev/null ||
  fail "two accounts with the same recorded organisation were not identified"
# The default account's login is the one Claude uses with CLAUDE_CONFIG_DIR
# unset; naming ~/.claude explicitly read a different, empty entry on macOS
# (#374). Each command goes through env, which runs the binary and never a
# shell function, so a shell-function wrapper cannot reroute it.
fix="$(jq -r '.checks[] | select(.id == "claude-logins") | .remediation' "$tmp/logins.json")"
[[ "$fix" == *"env -u CLAUDE_CONFIG_DIR claude auth status"* ]] ||
  fail "the default account's fix line does not unset CLAUDE_CONFIG_DIR: $fix"
[[ "$fix" != *"CLAUDE_CONFIG_DIR='$nb_home/.claude' "* && "$fix" != *"CLAUDE_CONFIG_DIR=$nb_home/.claude "* ]] ||
  fail "the default account's fix line names ~/.claude: $fix"
[[ "$fix" == *"env CLAUDE_CONFIG_DIR='$nb_home/.claude-acme' claude auth status"* ]] ||
  fail "a dedicated account's fix line does not go through env: $fix"
[[ "$fix" != *"; CLAUDE_CONFIG_DIR="* && "$fix" != "CLAUDE_CONFIG_DIR="* ]] ||
  fail "a fix line runs claude without env: $fix"

# The default record is ~/.claude.json, not ~/.claude/.claude.json.
# A decoy at the latter path must not turn distinct logins into a duplicate.
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-two"}}' >"$nb_home/.claude/.claude.json"
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-two"}}' >"$nb_home/.claude-acme/.claude.json"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/logins.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-logins" and .status == "PASS"
  and (.detail | contains("2 recorded logins use distinct organisations")))' "$tmp/logins.json" >/dev/null ||
  fail "distinct recorded organisations were reported as duplicate"

# An explicit account never compares with another, even when both match.
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-one"}}' >"$nb_home/.claude-acme/.claude.json"
for selected_account in default acme; do
  HOME="$nb_home" "$copy/bin/doctor.sh" --account "$selected_account" --json >"$tmp/logins.json" 2>/dev/null || true
  jq -e 'all(.checks[]; .id != "claude-logins")' "$tmp/logins.json" >/dev/null ||
    fail "--account $selected_account compared recorded logins"
done

# Missing or unreadable login metadata supplies no organisation to compare.
rm -f "$nb_home/.claude.json"
for login_metadata in absent '{}' '{"oauthAccount":null}' '{broken' '{} {}'; do
  [[ "$login_metadata" == absent ]] || printf '%s\n' "$login_metadata" >"$nb_home/.claude.json"
  HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/logins.json" 2>/dev/null || true
  jq -e 'any(.checks[]; .id == "claude-logins" and .status == "PASS"
    and (.detail | contains("not compared")))' "$tmp/logins.json" >/dev/null ||
    fail "fewer than two readable logins were compared: $login_metadata"
done

# The collision can be between two additional accounts; default need not match.
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-one"}}' >"$nb_home/.claude.json"
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-two"}}' >"$nb_home/.claude-acme/.claude.json"
mkdir -p "$nb_home/.claude-beta"
printf '%s\n' '{"oauthAccount":{"organizationUuid":"org-two"}}' >"$nb_home/.claude-beta/.claude.json"
git config --global --add llmctx.claudeAccount "beta=$nb_home/.claude-beta"
HOME="$nb_home" "$copy/bin/doctor.sh" --json >"$tmp/logins.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "claude-logins" and .status == "FAIL"
  and (.detail | contains("acme, beta")) and (.detail | contains("org-two"))
  and (.detail | contains("default") | not))' "$tmp/logins.json" >/dev/null ||
  fail "duplicate non-default accounts were not identified precisely"
rm -f "$nb_home/.claude.json" "$nb_home/.claude/.claude.json" \
  "$nb_home/.claude-acme/.claude.json" "$nb_home/.claude-beta/.claude.json"

git config --global --unset llmctx.skillBundle.claude.acme.value
git config --global --unset llmctx.skillBundle
git config --global --unset-all llmctx.claudeAccount

echo "doctor tests: passed"
