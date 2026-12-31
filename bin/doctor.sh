#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=bin/lib/skills.sh
source "$SCRIPT_DIR/lib/skills.sh"
# shellcheck source=bin/lib/accounts.sh
source "$SCRIPT_DIR/lib/accounts.sh"
# shellcheck source=bin/lib/agents.sh
source "$SCRIPT_DIR/lib/agents.sh"

output_json=0
quiet=0
account=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --json)
      output_json=1
      shift
      ;;
    --quiet)
      quiet=1
      shift
      ;;
    --account)
      account="${2:-}"
      shift 2
      ;;
    --account=*)
      account="${1#--account=}"
      shift
      ;;
    *)
      echo "usage: agent-harness doctor [--json|--quiet] [--account <name>]" >&2
      exit 2
      ;;
  esac
done

if [[ "$output_json" -eq 1 && "$quiet" -eq 1 ]]; then
  echo "usage: agent-harness doctor [--json|--quiet] [--account <name>]" >&2
  exit 2
fi

# jq is required by the installer and by the normal diagnostic renderer. Keep
# its own failure path independent so doctor can still explain a missing jq.
if ! command -v jq >/dev/null 2>&1; then
  if [[ "$quiet" -eq 0 ]]; then
    if [[ "$output_json" -eq 1 ]]; then
      printf '%s\n' '{"scope":"installation-and-accounts","estateChecked":false,"healthy":false,"checks":[{"id":"dependency-jq","status":"FAIL","detail":"jq is not installed","remediation":"install jq, then rerun agent-harness doctor"}]}'
    else
      echo "FAIL  dependency-jq           jq is not installed"
      echo "      fix: install jq, then rerun agent-harness doctor"
      echo "Result: 1 check(s) failed (installation and accounts; estate not checked)"
    fi
  fi
  exit 1
fi

findings="$(mktemp "${TMPDIR:-/tmp}/llmctx-doctor.XXXXXX")"
skill_catalog="$(mktemp "${TMPDIR:-/tmp}/llmctx-skill-catalog.XXXXXX")"
trap 'rm -f "$findings" "$skill_catalog"' EXIT
failures=0

add_check() {
  local id="$1" status="$2" detail="$3" remediation="$4"
  jq -cn \
    --arg id "$id" \
    --arg status "$status" \
    --arg detail "$detail" \
    --arg remediation "$remediation" \
    '{id:$id,status:$status,detail:$detail,remediation:$remediation}' \
    >>"$findings"
  [[ "$status" != "FAIL" ]] || failures=$((failures + 1))
}

if command -v git >/dev/null 2>&1; then
  add_check dependency-git PASS "git is installed" ""
else
  add_check dependency-git FAIL "git is not installed" "install git, then rerun agent-harness doctor"
fi
add_check dependency-jq PASS "jq is installed" ""
hash_available=1
if command -v shasum >/dev/null 2>&1 || command -v sha256sum >/dev/null 2>&1; then
  add_check dependency-sha256 PASS "SHA-256 hashing is available" ""
else
  hash_available=0
  add_check dependency-sha256 FAIL "shasum and sha256sum are missing" "install a SHA-256 command, then rerun agent-harness doctor"
fi

# Resolved before any check runs: an unreadable registry is itself the finding,
# and every account-scoped check below would otherwise report a partial machine
# as a healthy one.
accounts=""
accounts_error=""
if ! accounts="$(llmctx_accounts_selected "$account" 2>&1)"; then
  accounts_error="$accounts"
  accounts=""
fi

if [[ -n "$accounts_error" ]]; then
  add_check accounts FAIL "$accounts_error" "agent-harness account list"
else
  add_check accounts PASS \
    "Claude accounts: $(printf '%s\n' "$accounts" | cut -f1 | tr '\n' ' ' | sed 's/ $//')" ""
fi

# Doctor judges the checkout it runs from ($SRC): every adapter, skill and agent
# check below compares the accounts against this tree. Under worktree-per-branch
# that is often not the runtime the accounts were installed from, and a FAIL
# from there says nothing about the machine (#174). The installed runtime is the
# tree an account's CLAUDE.md imports its rules/ from; name both, and say so
# plainly when they differ. Informational, so it never fails on its own.
judged_checkout="$(cd "$SRC" && pwd -P)"
installed_runtime=""
while IFS=$'\t' read -r _ installed_account_dir; do
  [[ -n "$installed_account_dir" && -f "$installed_account_dir/CLAUDE.md" ]] || continue
  installed_runtime="$(sed -n 's#^@\(/.*\)/rules/[^/]*$#\1#p' "$installed_account_dir/CLAUDE.md" | head -1)"
  [[ -z "$installed_runtime" ]] || break
done <<<"$accounts"
checkout_note=""
if [[ -z "$installed_runtime" ]]; then
  add_check checkout PASS "judged $judged_checkout; no installed adapters name a runtime to compare it with" ""
elif [[ -d "$installed_runtime" && "$(cd "$installed_runtime" && pwd -P)" == "$judged_checkout" ]]; then
  add_check checkout PASS "judged $judged_checkout, the installed runtime" ""
else
  checkout_note="; judged $judged_checkout, not the installed runtime $installed_runtime"
  # bin/llmctx, not bin/agent-harness: the installed runtime may predate the rename.
  add_check checkout PASS \
    "judged $judged_checkout, which is NOT the installed runtime $installed_runtime: the adapter, skill and agent checks compare the accounts against this checkout" \
    "for this machine's health, run $installed_runtime/bin/llmctx doctor"
fi

codex_accounts=""
codex_accounts_error=""
if [[ -z "$account" ]]; then
  if ! codex_accounts="$(llmctx_accounts codex 2>&1)"; then
    codex_accounts_error="$codex_accounts"
    codex_accounts=""
  fi
  if [[ -n "$codex_accounts_error" ]]; then
    add_check codex-accounts FAIL "$codex_accounts_error" "agent-harness account list --provider codex"
  else
    add_check codex-accounts PASS \
      "Codex accounts: $(printf '%s\n' "$codex_accounts" | cut -f1 | tr '\n' ' ' | sed 's/ $//')" ""
  fi
fi

# These are file-level observations only. Codex project discovery depends on
# the launch directory and config; doctor does not parse config.toml or prove
# which instruction files a running client loaded.
if [[ -z "$account" && -z "$codex_accounts_error" ]]; then
  while IFS=$'\t' read -r codex_account_name codex_home; do
    [[ -n "$codex_account_name" ]] || continue
    guidance_suffix=""
    [[ "$codex_account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]] || guidance_suffix="[$codex_account_name]"
    codex_override="$codex_home/AGENTS.override.md"
    codex_base="$codex_home/AGENTS.md"
    # A failed file predicate does not prove absence: the home may be
    # unsearchable, or the path may be a directory or dangling symlink.
    # Search permission suffices here; listing the directory is unnecessary.
    if [[ ! -d "$codex_home" || ! -x "$codex_home" ]]; then
      add_check "codex-global-guidance$guidance_suffix" NOT_VERIFIED \
        "$codex_home is not a searchable directory; override presence and effective client guidance not verified" \
        "review the account directory and its search permissions"
    elif [[ -f "$codex_override" && -r "$codex_override" ]]; then
      if [[ -s "$codex_override" ]]; then
        if [[ -f "$codex_base" && -r "$codex_base" && -s "$codex_base" ]]; then
          add_check "codex-global-guidance$guidance_suffix" REVIEW \
            "$codex_override is nonempty; if loaded by Codex, it would take precedence over $codex_base, a readable nonempty regular fallback; inspected files, effective client guidance not verified" \
            "review $codex_override and establish an independent readable fallback at $codex_base before moving the override path aside; preserve the guidance contents"
        else
          add_check "codex-global-guidance$guidance_suffix" REVIEW \
            "$codex_override is nonempty; inspected readable regular file, effective client guidance not verified; usable fallback not established at $codex_base" \
            "review $codex_override and establish an independent readable fallback at $codex_base before moving the override path aside; preserve the guidance contents"
        fi
      else
        add_check "codex-global-guidance$guidance_suffix" PASS \
          "$codex_override is empty and skipped if loaded by Codex; inspected readable regular file, effective client guidance not verified" ""
      fi
    elif [[ -e "$codex_override" || -L "$codex_override" ]]; then
      add_check "codex-global-guidance$guidance_suffix" NOT_VERIFIED \
        "$codex_override is not a readable regular file (possibly a dangling link); effective client guidance not verified" \
        "review the override path, file type and read permissions"
    # Shell predicates also return false for metadata access errors. Python
    # is optional: only an actual ENOENT from lstat can confirm absence, and
    # no directory listing is needed (search-only homes remain inspectable).
    elif command -v python3 >/dev/null 2>&1 && python3 - "$codex_override" 2>/dev/null <<'PYTHON'; then
import errno
import os
import sys
try:
    os.lstat(sys.argv[1])
except OSError as exc:
    sys.exit(0 if exc.errno == errno.ENOENT else 1)
sys.exit(1)
PYTHON
      add_check "codex-global-guidance$guidance_suffix" PASS \
        "$codex_override is absent in a searchable account directory; inspected path, effective client guidance not verified" ""
    else
      add_check "codex-global-guidance$guidance_suffix" NOT_VERIFIED \
        "$codex_override presence could not be established; metadata access or the optional Python probe may be unavailable; effective client guidance not verified" \
        "review the override path and metadata permissions; Python 3 is needed to confirm an absent path"
    fi

    legacy_skill_dir="$codex_home/skills"
    agents_skill_dir="$HOME/.agents/skills"
    skill_paths="documented user path $agents_skill_dir"
    [[ -d "$agents_skill_dir" ]] || skill_paths="$skill_paths (absent)"
    if [[ -d "$legacy_skill_dir" ]]; then
      skill_paths="$skill_paths; legacy harness path $legacy_skill_dir exists"
    else
      skill_paths="$skill_paths; legacy harness path $legacy_skill_dir absent"
    fi
    if command -v codex >/dev/null 2>&1; then
      add_check "codex-guidance-coverage$guidance_suffix" NOT_VERIFIED \
        "$skill_paths; configured instruction byte limits and effective discovery are not parsed or verified" \
        "inspect Codex project instructions and config.toml in the client"
    else
      add_check "codex-guidance-coverage$guidance_suffix" NOT_VERIFIED \
        "$skill_paths; Codex CLI is unavailable, and configured instruction byte limits and effective discovery are not verified" \
        "install or open Codex to inspect effective guidance"
    fi
  done <<<"$codex_accounts"
fi

adapter_check=("$SCRIPT_DIR/build-adapters.sh" --check)
[[ -z "$account" ]] || adapter_check+=(--account "$account")
if "${adapter_check[@]}" >/dev/null 2>&1; then
  add_check adapters PASS "managed adapters and settings are current" ""
else
  add_check adapters FAIL "managed adapters or settings are missing or stale" "$SRC/install.sh"
fi

# A missing @import target produces NO error in Claude Code: the session runs
# without those rules.
#
# The adapters check above is stronger than it looks, so be clear about what
# this adds. render_claude derives these paths from the RUNNING script's own
# location, so a moved checkout, a pruned worktree or a hand edit all make the
# installed file differ from a fresh render and already FAIL there. And a
# deleted rules/ source is caught too, but only incidentally: render_codex cats
# those files, so its diff fails -- which means the catch disappears under
# `--account`, where codex rendering is skipped.
#
# That is the measured hole. With a rules/ source deleted and `--account`
# given, `build-adapters.sh --check` reports "all local adapters in sync" and
# exits 0, adapters PASSes, and only this check fails. render_claude names those
# paths without ever reading them, and preflight_sources is not on the --check
# path at all.
#
# Everywhere else the value is diagnostic rather than detective: adapters says
# "missing or stale" and points at install.sh, which never tells you which path
# is dead.
#
# Expect both checks to FAIL together in most real incidents, with different
# remedies. That is deliberate -- this one is the precise line -- so do not
# "fix" the duplication by weakening either. Making them exclusive would need
# --check to return distinct exit codes, i.e. a private protocol between two
# scripts.
check_claude_imports() {
  local file="$1" id="$2" out="" status=0
  out="$(llmctx_unresolved_imports "$file")" || status=$?

  if [[ "$status" -eq 2 ]]; then
    # The adapters check already FAILs for this, with the right remedy. A second
    # failure for one cause with a different remedy only misleads -- the same
    # reasoning as account-routes below. Reported as a line rather than omitted
    # so the --json shape stays stable per account.
    add_check "$id" PASS "imports not checked: CLAUDE.md is absent or unreadable (see the adapters check)" ""
    return 0
  fi

  local kind lineno raw resolved
  local ok=0 broken=0 skipped=0 shown=0 dead="" skipped_at=""
  while IFS=$'\t' read -r kind lineno raw resolved; do
    [[ -n "$kind" ]] || continue
    case "$kind" in
      ok) ok=$((ok + 1)) ;;
      unsupported)
        skipped=$((skipped + 1))
        skipped_at="$skipped_at $lineno"
        ;;
      *)
        broken=$((broken + 1))
        # Three is enough to diagnose. The text renderer gives one line per
        # check, and three absolute paths already wrap a terminal.
        if [[ "$shown" -lt 3 ]]; then
          [[ -z "$dead" ]] || dead="$dead; "
          dead="$dead$kind at line $lineno -> ${resolved:-$raw}"
          shown=$((shown + 1))
        fi
        ;;
    esac
  done <<<"$out"

  local remedy="$SRC/bin/build-adapters.sh, run from the primary checkout"

  if [[ "$broken" -gt 0 ]]; then
    [[ "$broken" -le "$shown" ]] || dead="$dead (+$((broken - shown)) more)"
    add_check "$id" FAIL "unresolved @import target(s): $dead" "$remedy"
    return 0
  fi

  # Zero resolved imports is a failure however it arises. A generated CLAUDE.md
  # always carries its three, which is what install_rendered's '^@' guard
  # asserts on the write path; this is its read-side twin. Reporting PASS with
  # "0 direct @imports resolve" was the bug a space-bearing checkout path hit --
  # self-contradictory on its face, and it hid exactly the fault this check
  # exists to find.
  if [[ "$ok" -eq 0 ]]; then
    if [[ "$skipped" -gt 0 ]]; then
      add_check "$id" FAIL \
        "no @import target could be checked ($skipped unsupported path form(s) at line${skipped_at})" \
        "$remedy"
      return 0
    fi
    # A generated CLAUDE.md always carries its imports, which is what
    # install_rendered's '^@' guard asserts on the write path. Zero of them
    # makes "every target resolved" technically true and practically a lie.
    add_check "$id" FAIL "no @import lines in CLAUDE.md" "$remedy"
    return 0
  fi

  # "direct" is the whole disclosure of the one-level limit, and it belongs on
  # the PASS line because that is the line a reader trusts.
  local detail="$ok direct @imports resolve"
  [[ "$skipped" -eq 0 ]] ||
    detail="$detail ($skipped skipped: unsupported path form at line${skipped_at})"
  add_check "$id" PASS "$detail" ""
}

if [[ -n "$accounts" ]]; then
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    if [[ "$account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]]; then
      check_claude_imports "$account_dir/CLAUDE.md" claude-imports
    else
      check_claude_imports "$account_dir/CLAUDE.md" "claude-imports[$account_name]"
    fi
  done <<<"$accounts"
else
  # Already reported by the accounts check above; see account-routes.
  add_check claude-imports PASS "imports not checked: account registry unreadable" ""
fi

if command -v git >/dev/null 2>&1 && git -C "$SRC" rev-parse --git-dir >/dev/null 2>&1; then
  hooks_path="$(git -C "$SRC" config --get core.hooksPath || true)"
  if [[ -n "$hooks_path" ]]; then
    add_check self-git-hook FAIL "core.hooksPath is managed externally: $hooks_path" "integrate the agent-harness checks into that hook framework"
    add_check self-policy-library FAIL "policy resolver could not be verified through core.hooksPath" "integrate the policy resolver into that hook framework"
    add_check self-local-checks FAIL "local checks could not be verified through core.hooksPath" "integrate the agent-harness checks into that hook framework"
    add_check self-push-checks FAIL "push checks could not be verified through core.hooksPath" "integrate the agent-harness checks into that hook framework"
  else
    hooks_dir="$(git -C "$SRC" rev-parse --git-path hooks)"
    case "$hooks_dir" in /*) ;; *) hooks_dir="$SRC/$hooks_dir" ;; esac

    if [[ -x "$hooks_dir/pre-commit" ]] && cmp "$SCRIPT_DIR/git-hooks/pre-commit" "$hooks_dir/pre-commit" >/dev/null 2>&1; then
      add_check self-git-hook PASS "branch backstop is current" ""
    else
      add_check self-git-hook FAIL "branch backstop is missing or stale" "$SRC/install.sh"
    fi

    if [[ -f "$hooks_dir/llmctx-policy.sh" ]] && cmp "$SCRIPT_DIR/lib/policy.sh" "$hooks_dir/llmctx-policy.sh" >/dev/null 2>&1; then
      add_check self-policy-library PASS "Git hook policy resolver is current" ""
    else
      add_check self-policy-library FAIL "Git hook policy resolver is missing or stale" "$SRC/install.sh"
    fi

    if [[ -x "$hooks_dir/pre-commit.local" ]] && cmp "$SCRIPT_DIR/git-hooks/pre-commit-local.agent-harness" "$hooks_dir/pre-commit.local" >/dev/null 2>&1; then
      add_check self-local-checks PASS "repository-local checks are current" ""
    else
      add_check self-local-checks FAIL "repository-local checks are missing or stale" "$SRC/install.sh"
    fi

    if [[ -x "$hooks_dir/pre-push" ]] && cmp "$SCRIPT_DIR/git-hooks/pre-push-local.agent-harness" "$hooks_dir/pre-push" >/dev/null 2>&1; then
      add_check self-push-checks PASS "push checks (full test suite) are current" ""
    else
      add_check self-push-checks FAIL "push checks (full test suite) are missing or stale" "$SRC/install.sh"
    fi
  fi
else
  add_check self-git-hook FAIL "agent-harness source is not a Git repository" "clone agent-harness with Git"
  add_check self-policy-library FAIL "agent-harness source is not a Git repository" "clone agent-harness with Git"
  add_check self-local-checks FAIL "agent-harness source is not a Git repository" "clone agent-harness with Git"
  add_check self-push-checks FAIL "agent-harness source is not a Git repository" "clone agent-harness with Git"
fi

build_skill_catalog() {
  local source_dir name source_path content_hash duplicate_names
  for source_dir in "$SRC"/skills/*/ "$SRC"/vendor/*/; do
    [[ -f "$source_dir/SKILL.md" ]] || continue
    source_dir="${source_dir%/}"
    name="$(basename "$source_dir")"
    source_path="${source_dir#"$SRC/"}"
    content_hash="$(llmctx_skill_hash "$source_dir")" || return 1
    printf '%s\t%s\t%s\t%s\n' "$name" "$source_dir" "$source_path" "$content_hash" >>"$skill_catalog"
  done
  duplicate_names="$(cut -f1 "$skill_catalog" | LC_ALL=C sort | uniq -d)"
  [[ -z "$duplicate_names" ]] || return 1
}

skill_link_is_managed() {
  local destination="$1" link_target
  [[ -L "$destination" ]] || return 1
  link_target="$(readlink "$destination")"
  case "$link_target" in
    "$SRC"/skills/* | "$SRC"/vendor/*) return 0 ;;
    *) return 1 ;;
  esac
}

check_skill_target() {
  local target="$1" id="$2" bundle="${3:-all}" name source_dir source_path expected_hash destination
  local metadata_source metadata_hash metadata_mode actual_hash installed copies=0 links=0
  local issues="" expected_count=0 wanted

  if [[ ! -f "$SRC/skills/bundles.conf" && "$bundle" != all ]]; then
    add_check "$id" FAIL "bundle '$bundle' selected but no skills/bundles.conf in this release" \
      "$SRC/bin/agent-harness skills install --bundle all"
    return
  fi
  if ! llmctx_bundle_is_known "$SRC/skills/bundles.conf" "$bundle"; then
    add_check "$id" FAIL "unknown bundle '$bundle'" "$SRC/bin/agent-harness skills install --bundle <name>"
    return
  fi

  # Expect only what this target's bundle installs. Counting the whole
  # catalogue made a correctly narrowed install report every deliberately
  # absent skill as "needing attention", while skill-bundle passed alongside
  # it saying those absences were on purpose.
  wanted="$(mktemp "${TMPDIR:-/tmp}/llmctx-doctor-wanted.XXXXXX")"
  llmctx_bundle_skills "$SRC" "$bundle" "$wanted"

  while IFS=$'\t' read -r name source_dir source_path expected_hash; do
    [[ -n "$name" ]] || continue
    grep -Fxq "$name" "$wanted" || continue
    expected_count=$((expected_count + 1))
    destination="$target/$name"
    if [[ -L "$destination" && "$(readlink "$destination")" == "$source_dir" ]]; then
      links=$((links + 1))
    elif llmctx_skill_is_managed_copy "$destination"; then
      metadata_source="$(jq -r '.sourcePath // ""' "$destination/$LLMCTX_SKILL_MARKER_NAME")"
      metadata_hash="$(jq -r '.contentHash // ""' "$destination/$LLMCTX_SKILL_MARKER_NAME")"
      metadata_mode="$(jq -r '.mode // ""' "$destination/$LLMCTX_SKILL_MARKER_NAME")"
      actual_hash="$(llmctx_skill_hash "$destination" 2>/dev/null || true)"
      if [[ "$metadata_source" == "$source_path" && "$metadata_hash" == "$expected_hash" &&
        "$metadata_mode" == copy && "$actual_hash" == "$expected_hash" ]]; then
        copies=$((copies + 1))
      else
        issues="${issues}${issues:+, }$name"
      fi
    else
      issues="${issues}${issues:+, }$name"
    fi
  done <"$skill_catalog"

  if [[ -d "$target" ]]; then
    for installed in "$target"/*; do
      [[ -e "$installed" || -L "$installed" ]] || continue
      name="$(basename "$installed")"
      grep -Fxq "$name" "$wanted" && continue
      if llmctx_skill_is_managed_copy "$installed" || skill_link_is_managed "$installed"; then
        issues="${issues}${issues:+, }$name"
      fi
    done
  fi

  rm -f "$wanted"

  if [[ -n "$issues" ]]; then
    add_check "$id" FAIL "skills needing attention: $issues" "$SRC/bin/agent-harness skills install"
  elif [[ "$copies" -gt 0 && "$links" -gt 0 ]]; then
    add_check "$id" FAIL "managed skills mix copy and development modes" "$SRC/bin/agent-harness skills install"
  elif [[ "$links" -eq "$expected_count" ]]; then
    add_check "$id" PASS "$links development links are current" ""
  elif [[ "$copies" -eq "$expected_count" ]]; then
    add_check "$id" PASS "$copies managed copies are current" ""
  else
    add_check "$id" FAIL "managed skill set is incomplete" "$SRC/bin/agent-harness skills install"
  fi
}

# Retain scoped results for the summary; never resolve an unrelated default.
bundle_summary=""
bundle_failures=""
doctor_check_skill_account() {
  local provider="$1" name="$2" dir="$3" id="$1-skills" error_file error bundle source
  [[ "$name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]] || id="${id}[$name]"
  error_file="$(mktemp "${TMPDIR:-/tmp}/llmctx-doctor-bundle.XXXXXX")"
  if llmctx_bundle_resolve "$provider" "$name" "" "$SRC/skills/bundles.conf" 2>"$error_file"; then
    bundle="$LLMCTX_BUNDLE_SELECTION"
    source="$LLMCTX_BUNDLE_SOURCE"
    if llmctx_bundle_is_known "$SRC/skills/bundles.conf" "$bundle"; then
      bundle_summary="${bundle_summary}${bundle_summary:+, }$provider/$name='$bundle' ($source)"
      check_skill_target "$dir/skills" "$id" "$bundle"
    else
      error="unknown bundle '$bundle' from $source"
      [[ -f "$SRC/skills/bundles.conf" || "$bundle" == all ]] ||
        error="bundle '$bundle' from $source but no skills/bundles.conf in this release"
      add_check "$id" FAIL "$error" "inspect $source and reinstall managed skills"
      bundle_failures="${bundle_failures}${bundle_failures:+, }$provider/$name: $error"
    fi
  else
    error="$(cat "$error_file")"
    add_check "$id" FAIL "$error" "inspect $LLMCTX_BUNDLE_SOURCE and reinstall managed skills"
    bundle_failures="${bundle_failures}${bundle_failures:+, }$provider/$name: $error"
  fi
  rm -f "$error_file"
}

if [[ "$hash_available" -eq 1 ]] && [[ -n "$accounts" ]] && build_skill_catalog; then
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    doctor_check_skill_account claude "$account_name" "$account_dir"
  done <<<"$accounts"
  if [[ -z "$account" && -z "$codex_accounts_error" ]]; then
    while IFS=$'\t' read -r codex_account_name codex_account_dir; do
      [[ -n "$codex_account_name" ]] || continue
      doctor_check_skill_account codex "$codex_account_name" "$codex_account_dir"
    done <<<"$codex_accounts"
  fi
  if [[ -n "$bundle_failures" ]]; then
    add_check skill-bundle FAIL "$bundle_failures" "correct the reported bundle configuration"
  else
    add_check skill-bundle PASS "$bundle_summary" ""
  fi
else
  add_check claude-skills FAIL "managed skills could not be inventoried" "$SRC/bin/agent-harness skills install"
  [[ -n "$account" ]] ||
    add_check codex-skills FAIL "managed skills could not be inventoried" "$SRC/bin/agent-harness skills install"
fi

# Managed agents: one file per definition, ownership recorded in the target
# directory's sidecar manifest. The same four verdicts as skills — current,
# needing attention, mixed modes, nothing shipped — so a machine whose agents
# were never installed cannot read as healthy.
check_agent_target() {
  local target="$1" id="$2" provider="${3:-claude}" manifest issues="" expected=0 copies=0 links=0
  local name source_file destination extension=md names entries='{}'
  [[ "$provider" != codex ]] || extension=toml
  names="$(llmctx_agent_names "$SRC" "$provider")"
  manifest="$target/$LLMCTX_SKILL_MARKER_NAME"
  if [[ -e "$manifest" || -L "$manifest" ]]; then
    if ! entries="$(llmctx_agent_manifest_entries "$manifest" 2>/dev/null)"; then
      add_check "$id" FAIL "invalid agent ownership metadata: $manifest" "inspect $manifest before reinstalling managed agents"
      return
    fi
  fi
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    source_file="$SRC/agents/$name.md"
    expected=$((expected + 1))
    destination="$target/$name.$extension"
    if [[ "$provider" == claude && -L "$destination" ]]; then
      case "$(readlink "$destination")" in
        "$SRC"/agents/*)
          links=$((links + 1))
          continue
          ;;
      esac
      issues="$issues $name"
      continue
    fi
    if [[ ! -f "$destination" ]] ||
      ! jq -e --arg n "$name" 'has($n)' <<<"$entries" >/dev/null 2>&1 ||
      [[ "$(llmctx_skill_hash_file "$destination")" != "$(llmctx_agent_render "$provider" "$source_file" | llmctx_skill_hash_stream)" ]]; then
      issues="$issues $name"
      continue
    fi
    copies=$((copies + 1))
  done <<<"$names"
  if [[ -f "$manifest" ]]; then
    while IFS= read -r name; do
      [[ -n "$name" ]] || continue
      grep -Fxq "$name" <<<"$names" || issues="$issues $name(retired)"
    done < <(jq -r 'keys[]' <<<"$entries")
  fi
  if [[ -n "$issues" ]]; then
    add_check "$id" FAIL "agents needing attention:$issues" "$SRC/bin/agent-harness agents install"
  elif [[ "$expected" -eq 0 ]]; then
    add_check "$id" PASS "no agents shipped" ""
  elif [[ "$links" -gt 0 && "$copies" -gt 0 ]]; then
    add_check "$id" FAIL "managed agents mix copy and development modes" "$SRC/bin/agent-harness agents install"
  elif [[ "$links" -eq "$expected" ]]; then
    add_check "$id" PASS "$links development links are current" ""
  else
    add_check "$id" PASS "$copies managed agents are current" ""
  fi
}

# An account's hooks/ directory is installed into and never pruned, on purpose:
# a hook written by hand must survive a reinstall, and the settings merge keeps
# a PreToolUse entry naming a script this repository does not ship. The gap was
# that nothing ever SAID such a script was there (#52).
#
# Found live on this machine: two predecessors, one from July registered
# nowhere, one from August still listed in PreToolUse and so running on every
# Edit, Write and Bash call beside its managed successor -- which it could
# disagree with, because it hardcoded as a literal the path the managed guard
# reads from config. `doctor` reported healthy throughout.
#
# Reports, never prunes: an installer that deletes files it did not write is
# how a tool eats its user's own work. A script kept deliberately is declared
# with `git config --global --add llmctx.accountHook <basename>`, the same
# idiom as llmctx.repo, so this does not become a check a mature machine must
# learn to ignore.
#
# Managed is derived, not listed: a hook is managed when bin/claude-hooks has
# that basename, and a library when it is llmctx-<name>.sh and bin/lib/<name>.sh
# exists. A hardcoded list here would drift the first time HOOK_LIBS changed.
check_account_hooks() { # <hooks dir> <check id> <settings file> <account name>
  local hooks_dir="$1" id="$2" settings="$3" account="$4"
  local f base declared referenced cmd tok path
  local hook_tilde="~"
  local unmanaged="" registered="" dangling=""

  # Declared deliberate, globally or for this account. Additive rather than an
  # override: a per-account list is the point (each account's hooks/ is its
  # own, which the global key alone would couple), and a machine-wide script
  # should not have to be repeated per account.
  declared="$(
    git config --global --includes --get-all llmctx.accountHook 2>/dev/null || true
    git config --global --includes --get-all "llmctx.accountHook.$account" 2>/dev/null || true
  )"

  # A name this repository used to ship is still its own while it is only a
  # registration, or a file that is the shim v0.10.0 left there: an install
  # drops the one and removes the other, and until it runs the adapters check
  # reports both as drift. Any other file at that name is not proven ours, so
  # an install leaves it and this reports it like any other unmanaged hook.
  local retired
  retired="$(llmctx_retired_hooks "$SRC/bin/claude-hooks/retired.conf" "$account" | cut -d'|' -f1)"

  is_managed_hook() { # <basename>
    local b="$1" l
    [[ ! -f "$SRC/bin/claude-hooks/$b" ]] || return 0
    if [[ -n "$retired" ]] && grep -qxF "$b" <<<"$retired"; then
      [[ -e "$hooks_dir/$b" || -L "$hooks_dir/$b" ]] || return 0
      if llmctx_retired_hook_shim "$hooks_dir/$b"; then return 0; fi
    fi
    case "$b" in
      llmctx-*.sh)
        l="${b#llmctx-}"
        l="${l%.sh}"
        [[ ! -f "$SRC/bin/lib/$l.sh" ]] || return 0
        ;;
    esac
    grep -qxF "$b" <<<"$declared"
  }

  # Every path a settings hook command names, with the two spellings of home a
  # rendered settings file uses expanded, one per line. A command may be a
  # shell line rather than a bare path, so each whitespace-delimited token is
  # considered; a command may also be an ARRAY, which the previous filter's
  # split() errored on -- silently, so a registered hook read as unregistered.
  settings_hook_paths() {
    [[ -f "$settings" ]] || return 0
    jq -r '[(.hooks // {}) | .[]? | .[]? | (.hooks // [])[]? | .command]
      | map(if type == "array" then .[] else . end)
      | .[] | select(type == "string")' "$settings" 2>/dev/null |
      while IFS= read -r cmd; do
        for tok in $cmd; do
          tok="${tok%\"}"
          tok="${tok#\"}"
          tok="${tok%\'}"
          tok="${tok#\'}"
          tok="${tok//\$HOME/$HOME}"
          # The tilde is held in a variable: shellcheck reads a quoted literal
          # `~` as a failed expansion (SC2088), but this matches a tilde that
          # was TYPED into a settings file.
          case "$tok" in
            "$hook_tilde"/*) tok="$HOME/${tok#"$hook_tilde"/}" ;;
          esac
          printf '%s\n' "$tok"
        done
      done
  }

  if [[ ! -d "$hooks_dir" ]]; then
    add_check "$id" PASS "no hooks directory" ""
    return
  fi

  # FROM THE DIRECTORY: every file, whatever it is called. This was `*.sh`, and
  # a registered hook with no extension was therefore invisible -- a PASS on
  # the exact state this check exists to catch, because the two predecessors
  # that motivated it both happened to end in .sh. Directories are skipped; a
  # symlink to a script is a hook.
  for f in "$hooks_dir"/* "$hooks_dir"/.[!.]*; do
    [[ -e "$f" || -L "$f" ]] || continue
    [[ ! -d "$f" ]] || continue
    base="$(basename "$f")"
    is_managed_hook "$base" && continue
    referenced=0
    while IFS= read -r path; do
      [[ -n "$path" ]] || continue
      case "$path" in
        */*) [[ "$path" != "$hooks_dir/$base" ]] || referenced=1 ;;
        *) [[ "$path" != "$base" ]] || referenced=1 ;;
      esac
      [[ "$referenced" -eq 0 ]] || break
    done < <(settings_hook_paths)
    if [[ "$referenced" -eq 1 ]]; then
      registered="$registered $base"
    else
      unmanaged="$unmanaged $base"
    fi
  done

  # FROM THE SETTINGS: a registration pointing INTO this directory at something
  # that is not a managed name is a second enforcer even when the file is gone
  # -- and a registration whose file is missing is a hook that fails every call
  # it is supposed to guard. Either way the directory walk above cannot see it.
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    [[ "$path" == "$hooks_dir/"* ]] || continue
    base="${path#"$hooks_dir/"}"
    [[ "$base" != */* ]] || continue
    is_managed_hook "$base" && continue
    if [[ -e "$path" || -L "$path" ]]; then
      case " $registered " in *" $base "*) continue ;; esac
      registered="$registered $base"
    else
      case " $dangling " in *" $base "*) continue ;; esac
      dangling="$dangling $base"
    fi
  done < <(settings_hook_paths)

  if [[ -n "$registered" || -n "$dangling" ]]; then
    add_check "$id" FAIL \
      "unmanaged hook(s) STILL REGISTERED, running beside the managed ones:$registered${dangling:+; registered but MISSING:$dangling}${unmanaged:+; present but unregistered:$unmanaged}" \
      "remove the script and its settings entry, or keep it: git config --global --add llmctx.accountHook.$account <basename>"
  elif [[ -n "$unmanaged" ]]; then
    add_check "$id" FAIL "unmanaged hook(s) present, registered nowhere:$unmanaged" \
      "rm the script, or keep it: git config --global --add llmctx.accountHook.$account <basename>"
  else
    add_check "$id" PASS "no unmanaged hooks" ""
  fi
}

if [[ "$hash_available" -eq 1 ]] && [[ -n "$accounts" ]]; then
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    if [[ "$account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]]; then
      check_agent_target "$account_dir/agents" claude-agents
      check_account_hooks "$account_dir/hooks" claude-hooks "$account_dir/settings.json" "$account_name"
    else
      check_agent_target "$account_dir/agents" "claude-agents[$account_name]"
      check_account_hooks "$account_dir/hooks" "claude-hooks[$account_name]" "$account_dir/settings.json" "$account_name"
    fi
  done <<<"$accounts"
else
  add_check claude-agents FAIL "managed agents could not be inventoried" "$SRC/bin/agent-harness agents install"
fi

if [[ -z "$account" ]]; then
  if [[ "$hash_available" -eq 1 && -n "$codex_accounts" ]]; then
    while IFS=$'\t' read -r account_name account_dir; do
      [[ -n "$account_name" ]] || continue
      if [[ "$account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]]; then
        check_agent_target "$account_dir/agents" codex-agents codex
      else
        check_agent_target "$account_dir/agents" "codex-agents[$account_name]" codex
      fi
    done <<<"$codex_accounts"
  else
    add_check codex-agents FAIL "managed agents could not be inventoried" "$SRC/bin/agent-harness agents install --provider codex"
  fi
fi

# Codex skips a user hook until it has been trusted in /hooks, and asks again
# when its hooks.json entry changes (#239). Installed and untrusted looks
# exactly like installed and working, so Codex is asked: its app-server lists
# every hook it found with a trust status. Best effort, and said as such: no
# codex on PATH, or an app-server that does not answer, is "not checked" rather
# than a failure, because neither says the hook is untrusted.
#
# Not read-only: starting the app-server makes Codex create its own state in
# that home (an installation id, its databases) if it is not there yet, as
# opening Codex there would.
#
# The app-server reads from a FIFO and runs in the background, so doctor can
# wait for an answer for ten seconds and then stop it: a codex that does not
# exit when its input closes must not hang doctor, and macOS ships no
# `timeout`.
check_codex_hook_trust() { # <codex home> <check id>
  local dir="$1" id="$2" hook work resp answer status enabled warnings detail i pid
  local hook_id event registration matches count command
  if ! command -v codex >/dev/null 2>&1 ||
    [[ ! -f "$dir/hooks/codex-gate.sh" && ! -f "$dir/hooks/environment-notice.sh" ]]; then
    for hook in "$dir/hooks/codex-gate.sh" "$dir/hooks/environment-notice.sh"; do
      hook_id="$id"
      [[ "$hook" != */environment-notice.sh ]] || hook_id="$id:session-start"
      detail='codex is not on PATH'
      [[ -f "$hook" ]] || detail='the hook is not installed (see the adapters check)'
      add_check "$hook_id" PASS "Codex hook trust not checked: $detail" ""
    done
    return 0
  fi
  work="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-codex-hooks.XXXXXX")"
  resp="$work/answer"
  : >"$resp"
  mkfifo "$work/in"
  CODEX_HOME="$dir" codex app-server <"$work/in" >"$resp" 2>/dev/null &
  pid=$!
  # Opening the write end is what lets the app-server's read end open.
  exec 9>"$work/in"
  # From a subshell: an app-server that has already closed its input would
  # otherwise end doctor itself with SIGPIPE, which `|| true` does not catch.
  (
    printf '%s\n' \
      '{"method":"initialize","id":1,"params":{"clientInfo":{"name":"agent-harness-doctor","version":"0"}}}' \
      '{"method":"initialized"}'
    jq -nc --arg d "$dir" '{method: "hooks/list", id: 2, params: {cwds: [$d]}}'
  ) >&9 2>/dev/null || true
  i=0
  while [[ "$i" -lt 50 ]] && ! grep -q '"id":2' "$resp" 2>/dev/null && kill -0 "$pid" 2>/dev/null; do
    sleep 0.2
    i=$((i + 1))
  done
  exec 9>&-
  # Closing its input ends a well-behaved app-server; one that stays is stopped.
  # The group's stderr is discarded because bash 3.2 reports a killed job
  # there, and `doctor --quiet` promises to print nothing.
  {
    i=0
    while [[ "$i" -lt 10 ]] && kill -0 "$pid"; do
      sleep 0.1
      i=$((i + 1))
    done
    kill "$pid" || true
    i=0
    while [[ "$i" -lt 10 ]] && kill -0 "$pid"; do
      sleep 0.1
      i=$((i + 1))
    done
    kill -9 "$pid" || true
    wait "$pid" || true
  } 2>/dev/null
  answer="$(jq -cs 'map(select(type == "object" and .id == 2)) | .[0].result.data[0] // empty' "$resp" 2>/dev/null || true)"
  rm -rf "$work"
  warnings=""
  [[ -z "$answer" ]] || warnings="$(jq -r '[.warnings[]?, .errors[]?] | map(tostring) | join("; ")' <<<"$answer")"
  for hook in "$dir/hooks/codex-gate.sh" "$dir/hooks/environment-notice.sh"; do
    hook_id="$id"
    event=preToolUse
    if [[ "$hook" == */environment-notice.sh ]]; then
      hook_id="$id:session-start"
      event=sessionStart
    fi
    if [[ ! -f "$hook" || -z "$answer" ]]; then
      detail='codex app-server did not answer hooks/list'
      [[ -f "$hook" ]] || detail='the hook is not installed (see the adapters check)'
      add_check "$hook_id" PASS "Codex hook trust not checked: $detail" ""
      continue
    fi
    command="$(jq -nr --arg h "$hook" '$h | if test("^[A-Za-z0-9_./:-]+$") then . else @sh end')"
    registration="$(jq -c --arg h "$hook" --arg c "$command" --arg e "$event" '
      [.hooks[if $e == "preToolUse" then "PreToolUse" else "SessionStart" end][]?
       | . as $g | .hooks[]?
       | select(.type == "command" and (.command == $c or .command == $h))
       | {command:.command, matcher:($g.matcher // null)}]' "$dir/hooks.json" 2>/dev/null || echo '[]')"
    if ! jq -e --arg e "$event" 'length == 1 and
      .[0].matcher == (if $e == "preToolUse" then "Bash" else null end)' <<<"$registration" >/dev/null; then
      add_check "$hook_id" FAIL "Codex hook trust not verified: missing or ambiguous managed registration: $hook" "$SRC/install.sh"
      continue
    fi
    matches="$(jq -c --arg c "$(jq -r '.[0].command' <<<"$registration")" \
      --arg e "$event" --arg p "$dir/hooks.json" --argjson r "$registration" '
      [.hooks[]? | select(.command == $c and .eventName == $e and
        .source == "user" and .sourcePath == $p and .handlerType == "command" and
        (.matcher // null) == $r[0].matcher)]' <<<"$answer")"
    count="$(jq length <<<"$matches")"
    if [[ "$count" -gt 1 ]]; then
      add_check "$hook_id" FAIL "Codex hook trust not verified: ambiguous hooks/list registrations: $hook" "open Codex and inspect /hooks"
      continue
    fi
    status="$(jq -r '.[0].trustStatus // ""' <<<"$matches")"
    enabled="$(jq -r '.[0].enabled | if . == false then "false" else "true" end' <<<"$matches")"
    if [[ -z "$status" ]]; then
      detail="Codex hook trust not verified: Codex does not list the intended managed event and source registration for $hook"
      [[ -z "$warnings" ]] || detail="$detail; Codex reports: $warnings"
      add_check "$hook_id" FAIL "$detail" "$SRC/install.sh"
    elif [[ "$status" != "trusted" ]]; then
      add_check "$hook_id" FAIL "the managed Codex hook is $status, and Codex skips it until it is trusted: $hook" \
        "open Codex, run /hooks, and trust $hook"
    elif [[ "$enabled" == "false" ]]; then
      add_check "$hook_id" PASS "the managed Codex hook is trusted but disabled in /hooks, so it does nothing: $hook" ""
    else
      add_check "$hook_id" PASS "the managed Codex hook is trusted: $hook" ""
    fi
  done
}

# The default model and effort a Codex subagent takes when its role pins none,
# from config.toml's [agents] table (#533). Like the Claude account model,
# these are the person's choice, so nothing here fails. A profile or a -c
# override can still change them at launch; this reads the file only. Absence
# is reported only when the open fails with ENOENT, and an unreadable file or
# a Python without tomllib is not verified rather than taken as unset.
check_codex_subagent_defaults() { # <Codex home> <check id>
  local config="$1/config.toml" id="$2" summary rc=0
  # What clears a missing or too-old Python, and that nothing fails meanwhile (#815).
  local python_remedy="install Python 3.11 or later to report them; this check only reports, so doctor does not fail on it"
  if ! command -v python3 >/dev/null 2>&1; then
    add_check "$id" NOT_VERIFIED "python3 is not available to read $config; default subagent model and effort not reported" "$python_remedy"
    return
  fi
  summary="$(
    python3 - "$config" 2>/dev/null <<'PYTHON'
import sys
try:
    import tomllib
except ImportError:
    print("this python3 has no tomllib, which needs Python 3.11 or later")
    sys.exit(5)
try:
    with open(sys.argv[1], "rb") as stream:
        data = tomllib.load(stream)
except FileNotFoundError:
    sys.exit(3)
except (OSError, UnicodeDecodeError, tomllib.TOMLDecodeError) as exc:
    print(type(exc).__name__)
    sys.exit(4)
agents = data.get("agents")
if not isinstance(agents, dict):
    agents = {}
def shown(key):
    value = agents.get(key)
    return "unset" if value is None else " ".join(str(value).split())
print("default subagent model=" + shown("default_subagent_model")
      + ", effort=" + shown("default_subagent_reasoning_effort"))
PYTHON
  )" || rc=$?
  case "$rc" in
    0) add_check "$id" PASS "$summary in $config; a profile or -c override can still change it at launch" "" ;;
    3) add_check "$id" PASS "no config.toml at $config, so no default subagent model or effort is set" "" ;;
    4) add_check "$id" NOT_VERIFIED "$config could not be read (${summary:-error}); default subagent model and effort not reported" "check the file's permissions and TOML syntax" ;;
    5) add_check "$id" NOT_VERIFIED "$summary; default subagent model and effort not reported" "$python_remedy" ;;
    *) add_check "$id" NOT_VERIFIED "${summary:-$config could not be read}; default subagent model and effort not reported" "" ;;
  esac
}

if [[ -z "$account" && -z "$codex_accounts_error" ]]; then
  while IFS=$'\t' read -r codex_account_name codex_account_dir; do
    [[ -n "$codex_account_name" ]] || continue
    if [[ "$codex_account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]]; then
      check_codex_hook_trust "$codex_account_dir" codex-hook-trust
      check_codex_subagent_defaults "$codex_account_dir" codex-subagent-defaults
    else
      check_codex_hook_trust "$codex_account_dir" "codex-hook-trust[$codex_account_name]"
      check_codex_subagent_defaults "$codex_account_dir" "codex-subagent-defaults[$codex_account_name]"
    fi
  done <<<"$codex_accounts"
fi

# Model and effort are machine-local on purpose: a managed default would fight
# /model and per-session choice. So nothing here is ever a failure. What was
# missing is visibility: two accounts on one machine had drifted to different
# defaults by hand and no command said so. `context apply` writes the ceiling
# keys; `model` and `effortLevel` are the person's own.
# The report covers the account's settings.json and nothing else: each line says
# what that file declares, and that what a session runs is not verified. The
# launching shell's environment, a project or local setting, a flag or /model can
# still change it, and none of them is read here (#647). Accounts are compared
# only when every one of them was read, and only by what their files declare, so
# the same declaration in two locations is not a difference.
model_accounts=0
model_unread=""
model_first=""
model_same=1
model_listing=""
check_account_model() { # <settings file> <check id> <account name>
  local settings="$1" id="$2" name="$3" declared detail
  if [[ ! -f "$settings" ]]; then
    declared="no settings.json"
    detail="no settings.json at $settings, so it declares no model or effort; what a session runs is not verified"
  elif declared="$(jq -rs '
      def shown(absent): if . == null then absent else tostring | gsub("[[:cntrl:]]"; " ") end;
      if length != 1 or (.[0] | type) != "object" then error("not one object") else .[0] end
      | "model=" + (.model | shown("unset"))
      + ", effort=" + (.effortLevel | shown("unset"))
      + ", allowed=" + (.availableModels
          | if type == "array" then map(shown("null")) | join(",") else shown("any") end)
      + ", max effort=" + (.maxEffortLevel | shown("none"))
      + ", subagent model (env.CLAUDE_CODE_SUBAGENT_MODEL)="
      + ((.env | if type == "object" then .CLAUDE_CODE_SUBAGENT_MODEL else null end) | shown("unset"))
      + ", forced (env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE)="
      + ((.env | if type == "object" then .CLAUDE_CODE_SUBAGENT_MODEL_FORCE else null end) | shown("unset"))
      + ", subagent effort (env.CLAUDE_CODE_SUBAGENT_EFFORT)="
      + ((.env | if type == "object" then .CLAUDE_CODE_SUBAGENT_EFFORT else null end) | shown("unset"))
    ' "$settings" 2>/dev/null)"; then
    detail="$settings declares $declared; what a session runs is not verified"
  else
    detail="$settings could not be read as one JSON object; model not reported"
    model_unread="$model_unread${model_unread:+, }$name"
  fi
  add_check "$id" PASS "$detail" ""
  model_accounts=$((model_accounts + 1))
  if [[ "$model_accounts" -eq 1 ]]; then
    model_first="$declared"
  elif [[ "$declared" != "$model_first" ]]; then
    model_same=0
  fi
  if [[ "$declared" == "no settings.json" ]]; then
    model_listing="$model_listing${model_listing:+; }$name has no settings.json"
  else
    model_listing="$model_listing${model_listing:+; }$name declares $declared"
  fi
}
if [[ -n "$accounts" ]]; then
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    if [[ "$account_name" == "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]]; then
      check_account_model "$account_dir/settings.json" claude-model "$account_name"
    else
      check_account_model "$account_dir/settings.json" "claude-model[$account_name]" "$account_name"
    fi
  done <<<"$accounts"
  if [[ "$model_accounts" -gt 1 ]]; then
    if [[ -n "$model_unread" ]]; then
      add_check claude-model-agreement PASS "accounts not compared: settings.json could not be read for $model_unread" ""
    elif [[ "$model_same" -eq 1 && "$model_first" == "no settings.json" ]]; then
      add_check claude-model-agreement PASS "$model_accounts accounts have no settings.json, so none declares a model or effort" ""
    elif [[ "$model_same" -eq 1 ]]; then
      add_check claude-model-agreement PASS "$model_accounts accounts' settings files declare the same model and effort" ""
    else
      add_check claude-model-agreement PASS "the accounts' settings files differ, which may be deliberate: $model_listing" ""
    fi
  fi
fi

# Distinct directories are meant to select distinct logins. Compare only the
# organisation metadata recorded by Claude; this is not a live auth check.
if [[ -z "$account" && "$accounts" == *$'\n'* ]]; then
  login_records='[]'
  while IFS=$'\t' read -r account_name account_dir; do
    login_file="$account_dir/.claude.json"
    [[ "$account_name" != "$LLMCTX_ACCOUNT_DEFAULT_NAME" ]] || login_file="$HOME/.claude.json"
    [[ -f "$login_file" ]] || continue
    if ! login_org="$(jq -ers '
        if length == 1 then .[0].oauthAccount.organizationUuid
        | select(type == "string" and length > 0) else empty end
      ' "$login_file" 2>/dev/null)"; then
      continue
    fi
    login_records="$(jq -c --arg name "$account_name" --arg dir "$account_dir" --arg org "$login_org" \
      '. + [{account:$name, directory:$dir, organization:$org}]' <<<"$login_records")"
  done <<<"$accounts"
  login_count="$(jq length <<<"$login_records")"
  if [[ "$login_count" -lt 2 ]]; then
    add_check claude-logins PASS "logins not compared: fewer than two readable recorded logins" ""
  else
    login_duplicates="$(jq -c 'group_by(.organization) | map(select(length > 1))' <<<"$login_records")"
    if [[ "$login_duplicates" == '[]' ]]; then
      add_check claude-logins PASS "$login_count recorded logins use distinct organisations" ""
    else
      login_detail="$(jq -r 'map("organisation " + (.[0].organization | gsub("[[:cntrl:]]"; " "))
        + ": " + (map(.account) | join(", "))) | join("; ")' <<<"$login_duplicates")"
      # The default login is the one Claude reads with CLAUDE_CONFIG_DIR unset;
      # naming ~/.claude explicitly read a different entry, which reported
      # logged out on macOS (#374). env runs the binary, never a shell
      # function, so a shell-function wrapper that picks the account from the
      # folder cannot reroute it.
      login_commands="$(jq -r --arg default "$LLMCTX_ACCOUNT_DEFAULT_NAME" 'flatten | map(
        if .account == $default then "env -u CLAUDE_CONFIG_DIR"
        else "env CLAUDE_CONFIG_DIR=" + (.directory | @sh) end
        + " claude auth status") | join("; ")' <<<"$login_duplicates")"
      add_check claude-logins FAIL "$login_detail" \
        "$login_commands; for an incorrect login, run claude auth logout, then claude auth login, behind the same env prefix"
    fi
  fi
fi

# Account routes feed hooks/account-gate.sh. A route naming an account that is
# not registered makes the guard silent — it cannot judge what it cannot name —
# so that is the state to report, not an empty route list.
routes="$(git config --global --includes --get-all llmctx.accountRoute 2>/dev/null || true)"
if [[ -z "$routes" ]]; then
  add_check account-routes PASS "no account routes configured" ""
elif [[ -n "$accounts_error" ]]; then
  # The registry is already reported as broken; a second failure with a
  # different remedy for the same cause would only mislead.
  add_check account-routes PASS "routes not checked: account registry unreadable" ""
else
  # Check against the FULL registry, not the --account-filtered list, or
  # `doctor --account acme` fails a valid default= route with a remedy
  # (register default) that the registry refuses.
  all_accounts="$(llmctx_accounts 2>/dev/null || true)"
  bad_routes=""
  relative_routes=""
  route_summary=""
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    route_name="${entry%%=*}"
    route_path="${entry#*=}"
    known=0
    while IFS=$'\t' read -r account_name _; do
      [[ "$account_name" == "$route_name" ]] && known=1
    done <<<"$all_accounts"
    [[ "$known" -eq 1 ]] || bad_routes="$bad_routes $entry"
    # The tilde is held in a variable: shellcheck reads a quoted literal `~` as
    # a failed expansion (SC2088), but this matches text typed into git config.
    tilde="~"
    case "$route_path" in
      /* | "$tilde" | "$tilde"/*) ;;
      *) relative_routes="$relative_routes $entry" ;;
    esac
    route_summary="$route_summary, $route_path -> $route_name"
  done <<<"$routes"
  if [[ -n "$bad_routes" ]]; then
    add_check account-routes FAIL "route(s) name an unregistered account:$bad_routes" \
      "agent-harness account add <name> <dir>, or git config --global --unset llmctx.accountRoute <entry>"
  elif [[ -n "$relative_routes" ]]; then
    add_check account-routes FAIL "route path(s) are not absolute and will never match:$relative_routes" \
      "git config --global --unset llmctx.accountRoute <entry>; re-add with an absolute or ~/ path"
  else
    add_check account-routes PASS "routes:${route_summary#, }" ""
  fi
fi

# A repository .envrc under a routed tree that never runs `source_up_if_exists`
# shadows the directory-level .envrc carrying CLAUDE_CONFIG_DIR -- silently,
# direnv loads only the nearest file -- and the routing does not apply there.
# That is the state account-gate.sh and account-notice.sh then catch at run
# time; README has said so since the routes arrived. This names WHICH file,
# before a session is started in it.
#
# Presence, not position: `strict_env` or `dotenv` before the directive is an
# ordinary direnv file that does load its parent, and a check that fails
# ordinary files gets ignored. `source_env ../.envrc` is direnv's other way to
# load a parent and counts, but only when its argument reaches up a directory:
# `source_env_if_exists .envrc.local` is the common idiom for a LOCAL file and
# loads no parent at all, so it is exactly the shadowing file this exists to
# name. A directive after a guard such as `[ -f ../.envrc ] &&` counts. A
# commented-out directive does not, nor does a longer name that happens to
# contain one; a `#` anywhere earlier on the line hides it, which errs towards
# naming a file, where the person can see it. An empty file shadows too, so it
# fails.
#
# Depth is bounded: the routed directory's own .envrc is the parent and is not
# judged; repositories sit one level below it and worktrees two
# (<repo>-worktrees/<slug>), so the walk stops at three. .git and node_modules
# are pruned at every depth -- not `-mindepth 2`, which would suppress the prune
# at depth one and walk a vendored tree when a route names a repository
# directly. Every absolute route is walked whether or not the routes check
# above passed: a route to an unregistered account still has a parent .envrc
# to shadow, and a check that vanishes reads as nothing to report. Relative
# routes and directories that do not exist are the routes check's finding.
if [[ -n "$routes" ]]; then
  shadowing=""
  scanned=0
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    route_path="$(llmctx_account_expand_dir "${entry#*=}")"
    [[ "$route_path" == /* && -d "$route_path" ]] || continue
    while IFS= read -r envrc; do
      [[ -n "$envrc" ]] || continue
      [[ "$envrc" != "$route_path/.envrc" ]] || continue
      scanned=$((scanned + 1))
      grep -qE '^([^#]*[^A-Za-z0-9_#])?(source_up(_if_exists)?([^A-Za-z0-9_]|$)|source_env(_if_exists)?[[:space:]]+[^[:space:]#]*\.\.)' "$envrc" 2>/dev/null ||
        shadowing="$shadowing $envrc"
    done < <(find "$route_path" -maxdepth 3 \( -name .git -o -name node_modules \) -prune -o \( -type f -o -type l \) -name .envrc -print 2>/dev/null | LC_ALL=C sort)
  done <<<"$routes"
  if [[ -n "$shadowing" ]]; then
    add_check envrc-source-up FAIL \
      "repository .envrc file(s) under a routed tree never run source_up_if_exists, so the parent's CLAUDE_CONFIG_DIR does not apply there:$shadowing" \
      "add 'source_up_if_exists' to each file (its first line is the usual place), then direnv allow it"
  elif [[ "$scanned" -gt 0 ]]; then
    add_check envrc-source-up PASS "$scanned repository .envrc file(s) within three levels of a routed tree source their parent" ""
  else
    add_check envrc-source-up PASS "no repository .envrc within three levels of a routed tree" ""
  fi
fi

# Model tiers (#751): a model outside Claude and Codex has a tier only where
# this machine declares one. The file names models and tiers, no endpoints.
# Read from / so that no repository's own config takes part, the way
# `models list` reads it: system config counts, and only exit 1 is unset.
tiers_key_rc=0
(
  cd / || exit 2
  while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
  git config --get llmctx.modelTiers >/dev/null 2>&1
) || tiers_key_rc=$?
if [[ "$tiers_key_rc" == 1 ]]; then
  add_check model-tiers PASS "no model tiers declared (llmctx.modelTiers is unset), so a launch to a model outside Claude and Codex asks" ""
elif tiers_listing="$(cd / && "$SCRIPT_DIR/models.sh" list 2>&1)"; then
  if [[ -z "$tiers_listing" ]]; then
    add_check model-tiers PASS "llmctx.modelTiers names a file that declares no model" ""
  else
    add_check model-tiers PASS "model tiers declared: $(awk -F '\t' '{ printf "%s%s (%s, %s, tier %s)", (NR > 1 ? ", " : ""), $1, $2, $3, $4 }' <<<"$tiers_listing")" ""
  fi
else
  add_check model-tiers FAIL "${tiers_listing#agent-harness models: }" \
    "fix the file llmctx.modelTiers names, as docs/operations.md \"Model tiers\" describes"
fi

if [[ "$quiet" -eq 0 ]]; then
  if [[ "$output_json" -eq 1 ]]; then
    jq -s --argjson healthy "$([[ "$failures" -eq 0 ]] && echo true || echo false)" \
      --arg checkout "$judged_checkout" --arg installed "$installed_runtime" \
      '{scope:"installation-and-accounts",estateChecked:false,healthy:$healthy,checkout:$checkout,installedRuntime:$installed,checks:.}' "$findings"
  else
    while IFS= read -r finding; do
      status="$(jq -r '.status' <<<"$finding")"
      id="$(jq -r '.id' <<<"$finding")"
      detail="$(jq -r '.detail' <<<"$finding")"
      printf '%-5s %-24s %s\n' "$status" "$id" "$detail"
      remediation="$(jq -r '.remediation' <<<"$finding")"
      [[ -z "$remediation" ]] || printf '      fix: %s\n' "$remediation"
    done <"$findings"
    if [[ "$failures" -eq 0 ]]; then
      echo "Result: healthy (installation and accounts; estate not checked$checkout_note)"
    else
      echo "Result: $failures check(s) failed (installation and accounts; estate not checked$checkout_note)"
    fi
  fi
fi

[[ "$failures" -eq 0 ]]
