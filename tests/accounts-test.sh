#!/usr/bin/env bash
set -euo pipefail

# Cover for the failure that made accounts necessary: a second Claude config
# directory existed, `agent-harness install` reported success, and that directory had
# no skills, no hooks and a frozen copy of CLAUDE.md.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-accounts-test.XXXXXX")"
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
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"

CLI="$copy/bin/agent-harness"
acme_dir="$test_home/.claude-acme"

fail() {
  echo "accounts test failed: $*" >&2
  exit 1
}

# shellcheck source=fixtures/codex-stub-path.sh
source "$SCRIPT_DIR/fixtures/codex-stub-path.sh"

run() { HOME="$test_home" "$@"; }

# An unconfigured machine still has exactly one account.
output="$(run "$CLI" account list)"
[[ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" == 1 ]] || fail "empty registry listed more than the default"
grep -q "^default .*$test_home/.claude" <<<"$output" || fail "default account missing: $output"

# Codex homes are a separate provider registry. The existing account interface
# remains Claude by default, while an explicit provider exposes Codex's own
# default home and registrations.
codex_output="$(run "$CLI" account list --provider codex)"
[[ "$(printf '%s\n' "$codex_output" | wc -l | tr -d ' ')" == 1 ]] ||
  fail "empty Codex registry listed more than the default"
grep -q "^default .*$test_home/.codex" <<<"$codex_output" ||
  fail "default Codex account missing: $codex_output"
codex_acme_dir="$test_home/.codex-acme"
run "$CLI" account add --provider codex acme "$codex_acme_dir" >/dev/null ||
  fail "could not register a Codex account"
run "$CLI" account list --provider codex | grep "^acme " >/dev/null ||
  fail "registered Codex account was not listed"
[[ "$(run "$CLI" account list | wc -l | tr -d ' ')" == 1 ]] ||
  fail "Codex registration leaked into the Claude registry"
! run "$CLI" account add --provider other nope "$tmp/nope" 2>/dev/null ||
  fail "unknown provider was accepted"

run "$CLI" account add acme "$acme_dir" >/dev/null || fail "could not register an account"
run "$CLI" account list | grep "^acme " >/dev/null || fail "registered account was not listed"

# Refusals that must change nothing.
! run "$CLI" account add default "$tmp/elsewhere" 2>/dev/null || fail "reserved name was accepted"
! run "$CLI" account add acme "$tmp/elsewhere" 2>/dev/null || fail "duplicate name was accepted"
! run "$CLI" account add other "$acme_dir" 2>/dev/null || fail "duplicate directory was accepted"
! run "$CLI" account add Acme "$tmp/elsewhere" 2>/dev/null || fail "invalid name was accepted"
! run "$CLI" account add rel ./relative 2>/dev/null || fail "relative directory was accepted"
[[ "$(run "$CLI" account list | wc -l | tr -d ' ')" == 2 ]] || fail "a refused add changed the registry"

# A registry that cannot be parsed must stop the run, not silently shrink it.
git config --global --add llmctx.claudeAccount "no-equals-sign"
! run "$CLI" account list >/dev/null 2>&1 || fail "malformed registry entry was tolerated"
! run "$CLI" doctor --quiet 2>/dev/null || fail "doctor passed with a malformed registry"
git config --global --unset llmctx.claudeAccount "^no-equals-sign$"

# A second account is normally made by copying the first, so it arrives holding
# the ORIGINAL account's hook paths and its own local preferences.
mkdir -p "$acme_dir"
jq -n '{
  theme: "dark",
  hooks: {PreToolUse: [{matcher: "Edit|Write|NotebookEdit|Bash",
    hooks: [{type: "command", command: "$HOME/.claude/hooks/branch-gate.sh"}]}]}
}' >"$acme_dir/settings.json"

run "$copy/install.sh" >/dev/null || fail "install failed"

for dir in "$test_home/.claude" "$acme_dir"; do
  [[ -f "$dir/CLAUDE.md" ]] || fail "$dir has no CLAUDE.md"
  [[ -f "$dir/settings.json" ]] || fail "$dir has no settings.json"
  [[ -x "$dir/hooks/branch-gate.sh" ]] || fail "$dir has no branch-gate hook"
  [[ -d "$dir/skills/codebase-design" ]] || fail "$dir has no skills"
done
for dir in "$test_home/.codex" "$codex_acme_dir"; do
  [[ -f "$dir/AGENTS.md" ]] || fail "$dir has no AGENTS.md"
  [[ -d "$dir/skills/codebase-design" ]] || fail "$dir has no skills"
done

# Each account's settings must point at ITS OWN hooks. Borrowing the default
# account's directory works until that one is reset, and then the guard is
# unwired with nothing to show for it.
jq -e '[.hooks.PreToolUse[].hooks[].command] | index("$HOME/.claude-acme/hooks/branch-gate.sh") != null' \
  "$acme_dir/settings.json" >/dev/null || fail "acme settings point at another account's hooks"
jq -e '[.hooks.PreToolUse[].hooks[].command] | index("$HOME/.claude/hooks/branch-gate.sh") != null' \
  "$test_home/.claude/settings.json" >/dev/null || fail "default settings hook path changed"
grep -q '`~/.claude-acme/hooks/branch-gate.sh`' "$acme_dir/CLAUDE.md" ||
  fail "acme CLAUDE.md names another account's hook path"

# The inherited path must be RE-POINTED, not left beside the corrected one.
# A duplicate entry wires the same guard twice and looks like it is working.
[[ "$(jq '[.hooks.PreToolUse[].hooks[] | select(.command | endswith("branch-gate.sh"))] | length' \
  "$acme_dir/settings.json")" == 1 ]] || fail "a copied account kept a stale duplicate hook entry"
jq -e '.theme == "dark"' "$acme_dir/settings.json" >/dev/null ||
  fail "the copied account's own settings were lost"

run "$CLI" doctor --json >"$tmp/health.json" || fail "doctor reported an unhealthy machine"
jq -e 'any(.checks[]; .id == "claude-skills[acme]" and .status == "PASS")' "$tmp/health.json" >/dev/null ||
  fail "doctor did not check the second account"
jq -e 'any(.checks[]; .id == "accounts" and (.detail | test("acme")))' "$tmp/health.json" >/dev/null ||
  fail "doctor did not report the account list"
jq -e 'any(.checks[]; .id == "codex-accounts" and (.detail | test("acme")))' "$tmp/health.json" >/dev/null ||
  fail "doctor did not report the Codex account list"
jq -e 'any(.checks[]; .id == "codex-skills[acme]" and .status == "PASS")' "$tmp/health.json" >/dev/null ||
  fail "doctor did not check the second Codex account"

# A missing skill in ONE account is a failure, even when the other is complete.
rm -rf "$acme_dir/skills/codebase-design"
! run "$CLI" doctor --quiet 2>/dev/null || fail "a stripped second account was reported healthy"
run "$CLI" skills install --account acme >/dev/null || fail "narrowed install failed"
[[ -d "$acme_dir/skills/codebase-design" ]] || fail "narrowed install did not repair the account"
run "$CLI" doctor --quiet || fail "machine unhealthy after repair"

! run "$CLI" skills install --account nope 2>/dev/null || fail "unknown account was accepted"

# Unregistering is a config change, not a deletion.
run "$CLI" account remove acme >/dev/null || fail "could not unregister"
if run "$CLI" account list | grep "^acme " >/dev/null; then fail "unregistered account still listed"; fi
[[ -d "$acme_dir/skills" ]] || fail "unregistering deleted the config directory"
! run "$CLI" account remove default 2>/dev/null || fail "the default account was unregistered"

run "$CLI" account remove --provider codex acme >/dev/null || fail "could not unregister Codex account"
if run "$CLI" account list --provider codex | grep "^acme " >/dev/null; then
  fail "unregistered Codex account still listed"
fi
[[ -d "$codex_acme_dir/skills" ]] || fail "unregistering deleted the Codex home"

# --- a tilde this tool does not expand is named, not misdescribed (#92) -----
#
# `~other/cfg` is a path a shell would have made absolute. The registry used
# to refuse it with "is not absolute", which says nothing about the tilde, and
# `account add` did the same.
# shellcheck disable=SC2088  # a literal tilde is what gets stored and typed
git config --global --add llmctx.claudeAccount 'other=~someone-else/cfg'
set +e
out="$(HOME="$test_home" "$CLI" account list 2>&1)"
status=$?
set -e
[[ "$status" -ne 0 ]] || fail "a ~user account directory was accepted"
grep -q 'unexpanded tilde' <<<"$out" || fail "the registry did not name the tilde: $out"
grep -q 'is not absolute' <<<"$out" && fail "the registry still blamed absoluteness"
git config --global --unset llmctx.claudeAccount 'other=~someone-else/cfg'

set +e
out="$(HOME="$test_home" "$CLI" account add other '~someone-else/cfg' 2>&1)"
status=$?
set -e
[[ "$status" -ne 0 ]] || fail "account add accepted a ~user directory"
grep -q 'unexpanded tilde' <<<"$out" || fail "account add did not name the tilde: $out"

# ...while the two forms this tool DOES expand keep working.
# shellcheck disable=SC2088  # a literal tilde is what a person types here
HOME="$test_home" "$CLI" account add tildeok '~/.claude-tildeok' >/dev/null ||
  fail "a ~/ directory was refused"
HOME="$test_home" "$CLI" account list | grep "$test_home/.claude-tildeok" >/dev/null ||
  fail "a ~/ directory was not expanded against HOME"
HOME="$test_home" "$CLI" account remove tildeok >/dev/null

# A `~user` @import target inside a generated CLAUDE.md is reported as
# unsupported rather than resolved against the file's own directory, which is
# a path nobody wrote.
mkdir -p "$tmp/imports"
printf '%s\n' '# Account' '' '@~someone-else/rules.md' >"$tmp/imports/CLAUDE.md"
out="$(bash -c "source '$copy/bin/lib/accounts.sh'; llmctx_unresolved_imports '$tmp/imports/CLAUDE.md'")"
grep -q '^unsupported' <<<"$out" ||
  fail "a ~user @import target was not reported unsupported: $out"

rm -rf "$tmp"
echo "accounts tests: passed"
