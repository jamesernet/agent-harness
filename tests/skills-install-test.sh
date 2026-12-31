#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-skills-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
fixture="$tmp/source"
mkdir -p "$fixture/bin/lib" "$fixture/skills/owned" "$fixture/vendor/vendored"
cp "$SRC/bin/agent-harness" "$SRC/bin/account.sh" "$SRC/bin/skills-install.sh" "$fixture/bin/"
cp "$SRC/bin/lib/skills.sh" "$SRC/bin/lib/accounts.sh" "$fixture/bin/lib/"
printf '%s\n' '# Owned skill' >"$fixture/skills/owned/SKILL.md"
printf '%s\n' '# Vendored skill' >"$fixture/vendor/vendored/SKILL.md"
printf '%s\n' 'default|owned' 'default|vendored' >"$fixture/skills/bundles.conf"
git -C "$fixture" init -q
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME

fail() {
  echo "skill install test failed: $*" >&2
  exit 1
}

copy_home="$tmp/copy-home"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
for target in "$copy_home/.claude/skills" "$copy_home/.codex/skills"; do
  [[ -d "$target/owned" && ! -L "$target/owned" ]] || fail "owned skill was not copied"
  [[ -d "$target/vendored" && ! -L "$target/vendored" ]] || fail "vendored skill was not copied"
  jq -e '.schemaVersion == 1 and .managedBy == "jamesernet/llm-context" and .mode == "copy" and (.contentHash | length) == 64' \
    "$target/owned/.llmctx-managed.json" >/dev/null || fail "copy metadata is invalid"
done

# Invalid specs and empty/error config reads must leave every existing target intact.
printf '%s\n' 'core|owned' >>"$fixture/skills/bundles.conf"
for invalid in 'c.re' '' ',core' 'core,' 'core,,default'; do
  if HOME="$copy_home" "$fixture/bin/skills-install.sh" --bundle "$invalid" >"$tmp/invalid.log" 2>&1; then
    fail "invalid bundle '$invalid' was accepted"
  fi
  for provider in claude codex; do
    [[ -f "$copy_home/.$provider/skills/vendored/.llmctx-managed.json" ]] || fail "invalid bundle pruned $provider"
  done
done
for invalid in 'c.re' ''; do
  git config --global llmctx.skillBundle.codex.default.value "$invalid"
  if HOME="$copy_home" "$fixture/bin/skills-install.sh" >"$tmp/invalid.log" 2>&1; then
    fail "invalid qualified bundle '$invalid' was accepted"
  fi
  [[ -d "$copy_home/.claude/skills/vendored" && -d "$copy_home/.codex/skills/vendored" ]] || fail "late invalid target pruned skills"
done
git config --global --unset llmctx.skillBundle.codex.default.value
printf '%s\n' '[broken' >"$tmp/broken.gitconfig"
if GIT_CONFIG_GLOBAL="$tmp/broken.gitconfig" HOME="$copy_home" "$fixture/bin/skills-install.sh" >"$tmp/invalid.log" 2>&1; then
  fail "failed config read was accepted"
fi
[[ -d "$copy_home/.claude/skills/vendored" ]] || fail "failed read pruned skills"

# Trailing newlines must survive resolution until validation. Snapshot every
# target's paths, inodes, contents and link destinations before each attempt.
source "$SRC/bin/lib/skills.sh"
snapshot_newline_targets() {
  local entry
  find "$copy_home/.claude/skills" "$copy_home/.claude-one/skills" "$copy_home/.codex/skills" -print |
    LC_ALL=C sort | while IFS= read -r entry; do
    ls -id "$entry"
    if [[ -L "$entry" ]]; then
      readlink "$entry"
    elif [[ -f "$entry" ]]; then
      llmctx_skill_hash_file "$entry"
    fi
  done
}
cp "$fixture/skills/bundles.conf" "$tmp/original-bundles"
printf '%s\n' 'default|owned' 'core|vendored' >"$fixture/skills/bundles.conf"
git config --global --add llmctx.claudeAccount "1=$copy_home/.claude-one"
git config --global llmctx.skillBundle default
git config --global llmctx.skillBundle.claude.1.value core
for newline_mode in copy dev; do
  newline_args=(--bundle all)
  newline_install_args=(--account=)
  if [[ "$newline_mode" == dev ]]; then
    newline_args+=(--dev)
    newline_install_args+=(--dev)
  fi
  HOME="$copy_home" "$fixture/bin/skills-install.sh" "${newline_args[@]}" >/dev/null
  for newline_value in $'default\n' $'default\n\n'; do
    for newline_source in config cli; do
      snapshot_newline_targets >"$tmp/newline-before"
      newline_status=0
      if [[ "$newline_source" == config ]]; then
        git config --global llmctx.skillBundle.codex.default.value "$newline_value"
        HOME="$copy_home" "$fixture/bin/skills-install.sh" "${newline_install_args[@]}" >"$tmp/newline-invalid.log" 2>&1 || newline_status=$?
        git config --global --unset llmctx.skillBundle.codex.default.value
      else
        HOME="$copy_home" "$fixture/bin/skills-install.sh" "${newline_args[@]}" --bundle "$newline_value" >"$tmp/newline-invalid.log" 2>&1 || newline_status=$?
      fi
      snapshot_newline_targets >"$tmp/newline-after"
      cmp "$tmp/newline-before" "$tmp/newline-after" >/dev/null || fail "trailing newline in $newline_source changed $newline_mode targets"
      [[ "$newline_status" -ne 0 ]] || fail "trailing newline in $newline_source accepted"
    done
  done
done
git config --global --unset-all llmctx.claudeAccount
git config --global --unset llmctx.skillBundle.claude.1.value
git config --global --unset llmctx.skillBundle
cp "$tmp/original-bundles" "$fixture/skills/bundles.conf"
HOME="$copy_home" "$fixture/bin/skills-install.sh" >/dev/null

# Config must be read once per target; a later read may yield another selection.
mkdir -p "$tmp/git-shim"
real_git="$(command -v git)"
cat >"$tmp/git-shim/git" <<'SH'
#!/usr/bin/env bash
if [[ "$*" == 'config --global --includes --null --get llmctx.skillBundle.claude.default.value' ]]; then
  if [[ -f "$BUNDLE_READ_MARKER" ]]; then
    printf '%s\0' default
  else
    touch "$BUNDLE_READ_MARKER"
    printf '%s\0' core
  fi
else
  exec "$BUNDLE_REAL_GIT" "$@"
fi
SH
chmod +x "$tmp/git-shim/git"
PATH="$tmp/git-shim:$PATH" BUNDLE_REAL_GIT="$real_git" BUNDLE_READ_MARKER="$tmp/read-marker" \
  HOME="$copy_home" "$fixture/bin/skills-install.sh" >/dev/null
[[ ! -e "$copy_home/.claude/skills/vendored" ]] || fail "write re-read the validated bundle"
HOME="$copy_home" "$fixture/bin/skills-install.sh" >/dev/null

# Every registered Codex home receives the same managed skill contract as the
# default home. Credentials and unmanaged files remain outside this installer.
codex_acme="$copy_home/.codex-acme"
HOME="$copy_home" "$fixture/bin/agent-harness" account add --provider codex acme "$codex_acme" >/dev/null
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
[[ -d "$codex_acme/skills/owned" ]] || fail "registered Codex home received no skills"
printf '%s\n' 'preserve me' >"$codex_acme/local.txt"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
[[ "$(cat "$codex_acme/local.txt")" == "preserve me" ]] ||
  fail "Codex install changed an unmanaged file"

printf '%s\n' '# Updated owned skill' >"$fixture/skills/owned/SKILL.md"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
cmp "$fixture/skills/owned/SKILL.md" "$copy_home/.claude/skills/owned/SKILL.md" >/dev/null ||
  fail "managed copy was not updated"

HOME="$copy_home" "$fixture/bin/agent-harness" skills install --dev >/dev/null
[[ -L "$copy_home/.claude/skills/owned" ]] || fail "managed copy did not switch to development mode"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
[[ -d "$copy_home/.claude/skills/owned" && ! -L "$copy_home/.claude/skills/owned" ]] ||
  fail "development link did not switch back to copy mode"

rm -rf "$fixture/vendor/vendored"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install >/dev/null
[[ ! -e "$copy_home/.claude/skills/vendored" ]] || fail "retired managed skill was not pruned"

mkdir -p "$fixture/skills/local" "$copy_home/.claude/skills/local"
printf '%s\n' '# Local source' >"$fixture/skills/local/SKILL.md"
printf '%s\n' 'keep me' >"$copy_home/.claude/skills/local/local.txt"
if HOME="$copy_home" "$fixture/bin/agent-harness" skills install --bundle all >/dev/null 2>&1; then
  fail "unmanaged directory conflict was accepted"
fi
[[ "$(cat "$copy_home/.claude/skills/local/local.txt")" == "keep me" ]] || fail "unmanaged directory was changed"

# An unmanaged directory whose content is exactly what would be installed is
# adopted -- marker written, nothing else changed -- instead of being a
# conflict. This is the Cloudflare plugin writing the same skill at the same
# upstream commit as our pin; a byte that differs is still a conflict.
rm -rf "$copy_home/.claude/skills/owned"
cp -R "$fixture/skills/owned" "$copy_home/.claude/skills/owned"
[[ ! -f "$copy_home/.claude/skills/owned/.llmctx-managed.json" ]] || fail "test setup: the copy is already marked"
# (The `local` conflict above is left in place on purpose, so every install
# from here on exits non-zero; the assertions read the output and the marker.)
out="$(HOME="$copy_home" "$fixture/bin/agent-harness" skills install --bundle all 2>&1 || true)"
grep -q "adopted: $copy_home/.claude/skills/owned" <<<"$out" || fail "an identical unmanaged directory was not adopted: $out"
grep -q "conflict: .*skills/owned" <<<"$out" && fail "an identical unmanaged directory was reported as a conflict"
jq -e '.managedBy == "jamesernet/llm-context"' "$copy_home/.claude/skills/owned/.llmctx-managed.json" >/dev/null ||
  fail "adopted directory has no marker"
rm -rf "$copy_home/.claude/skills/owned"
cp -R "$fixture/skills/owned" "$copy_home/.claude/skills/owned"
printf '%s\n' 'one byte more' >>"$copy_home/.claude/skills/owned/SKILL.md"
out="$(HOME="$copy_home" "$fixture/bin/agent-harness" skills install 2>&1 || true)"
grep -q "conflict: $copy_home/.claude/skills/owned is not managed" <<<"$out" ||
  fail "an unmanaged directory that DIFFERS was not reported as a conflict: $out"
grep -q 'one byte more' "$copy_home/.claude/skills/owned/SKILL.md" || fail "a differing unmanaged directory was overwritten"
rm -rf "$copy_home/.claude/skills/owned"
HOME="$copy_home" "$fixture/bin/agent-harness" skills install --bundle all >/dev/null 2>&1 || true
[[ -f "$copy_home/.claude/skills/owned/.llmctx-managed.json" ]] || fail "reinstall after the conflict did not restore the managed copy"

dev_home="$tmp/dev-home"
HOME="$dev_home" "$fixture/bin/agent-harness" skills install --dev >/dev/null
for target in "$dev_home/.claude/skills" "$dev_home/.codex/skills"; do
  [[ -L "$target/owned" ]] || fail "development skill was not linked"
  [[ "$(readlink "$target/owned")" == "$fixture/skills/owned" ]] || fail "development link points to the wrong source"
done

if HOME="$dev_home" "$fixture/bin/agent-harness" skills install --unknown >/dev/null 2>&1; then
  fail "unknown option was accepted"
fi

# --- bundles ----------------------------------------------------------------
#
# Narrowing must actually narrow, and must PRUNE what it drops — an install that
# only ever adds cannot reduce anything, which was the whole point.

bhome="$tmp/bundle-home"
rm -rf "$bhome" && mkdir -p "$bhome"

HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle all >/dev/null 2>&1 || fail "all-bundle install failed"
all_n="$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
[ "$all_n" -gt 0 ] || fail "default install produced no skills"

HOME="$bhome" "$SRC/bin/skills-install.sh" >/dev/null 2>&1 || fail "default install failed"
default_n="$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
[ "$default_n" -lt "$all_n" ] || fail "default bundle did not narrow the installed set"
[ -d "$bhome/.claude/skills/repo-knowledge" ] || fail "default bundle is missing repo-knowledge"
[ -d "$bhome/.claude/skills/diagnose-bugs" ] || fail "default bundle is missing diagnose-bugs"
[ -d "$bhome/.claude/skills/tdd" ] || fail "default bundle is missing tdd"

HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle all >/dev/null 2>&1 || fail "reset all bundle failed"
HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle core >/dev/null 2>&1 || fail "--bundle core failed"
core_n="$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
[ "$core_n" -lt "$all_n" ] || fail "core bundle did not narrow the installed set ($core_n vs $all_n)"
[ -d "$bhome/.claude/skills/codebase-design" ] || fail "core bundle is missing codebase-design"
[ -d "$bhome/.claude/skills/review-kyc-aml" ] && fail "core bundle installed a fintech skill"

# Inclusion is transitive: website pulls in core.
HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle website >/dev/null 2>&1 || fail "--bundle website failed"
[ -d "$bhome/.claude/skills/review-product-ux" ] || fail "website bundle is missing review-product-ux"
[ -d "$bhome/.claude/skills/codebase-design" ] || fail "website bundle did not include core transitively"

# Comma-separated bundles union rather than being read as one name.
HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle webapp,fintech >/dev/null 2>&1 || fail "comma-separated bundles failed"
[ -d "$bhome/.claude/skills/review-kyc-aml" ] || fail "second bundle in the list was not applied"
[ -d "$bhome/.claude/skills/review-product-ux" ] || fail "first bundle in the list was not applied"

# A typo must change nothing. Resolving an unknown name to the empty set would
# prune every installed skill.
before="$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
if HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle nope >/dev/null 2>&1; then
  fail "an unknown bundle was accepted"
fi
after="$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
[ "$before" = "$after" ] || fail "an unknown bundle changed the installed set ($before -> $after)"
if HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle core,nope >/dev/null 2>&1; then
  fail "an unknown bundle inside a list was accepted"
fi
[ "$before" = "$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')" ] ||
  fail "a bad name in a bundle list still changed the installed set"

# Every bundle in the shipped file must resolve to at least one real skill.
while IFS= read -r b; do
  [ -n "$b" ] || continue
  HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle "$b" >/dev/null 2>&1 ||
    fail "shipped bundle '$b' failed to install"
  [ "$(find "$bhome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')" -gt 0 ] ||
    fail "shipped bundle '$b' resolved to nothing"
done < <(grep -v '^#' "$SRC/skills/bundles.conf" | grep -v '^$' | cut -d'|' -f1 | sort -u)

# The converse of the check above: every shipped skill must resolve into at
# least one bundle, or it only ever installs under `all`.
while IFS= read -r skill; do
  [ -n "$skill" ] || continue
  grep -q "^[a-z0-9-]*|${skill}\$" "$SRC/skills/bundles.conf" ||
    fail "shipped skill '$skill' belongs to no bundle"
done < <(find "$SRC/skills" -mindepth 2 -maxdepth 2 -name SKILL.md -print |
  sed 's#/SKILL.md$##' | awk -F/ '{print $NF}' | sort -u)

# --- metered: the default must not acquire a skill that bills money -----------
#
# `default` is what a fresh account resolves to with no llmctx.skillBundle set.
# Every metered member must be absent under the default and present when the
# bundle is named.
metered_members() {
  grep '^metered|' "$SRC/skills/bundles.conf" | cut -d'|' -f2 | grep -v '^+' || true
}

HOME="$bhome" "$SRC/bin/skills-install.sh" >/dev/null 2>&1 || fail "default install failed"
metered_n=0
while IFS= read -r skill; do
  [ -n "$skill" ] || continue
  metered_n=$((metered_n + 1))
  [ -d "$bhome/.claude/skills/$skill" ] &&
    fail "the default install acquired metered skill '$skill'"
done < <(metered_members)
[ "$metered_n" -gt 0 ] ||
  fail "bundles.conf lists no metered skills, so this check proves nothing"

HOME="$bhome" "$SRC/bin/skills-install.sh" --bundle webapp,metered >/dev/null 2>&1 ||
  fail "--bundle webapp,metered failed"
while IFS= read -r skill; do
  [ -n "$skill" ] || continue
  [ -d "$bhome/.claude/skills/$skill" ] ||
    fail "naming the metered bundle did not install '$skill'"
done < <(metered_members)
[ -d "$bhome/.claude/skills/review-product-ux" ] ||
  fail "metered beside webapp dropped the webapp skills"

# The library resolves `all` a second time for doctor (bin/lib/skills.sh), and a
# doctor that disagrees with the installer reports a correct install as broken.
# Asserted directly, because nothing else exercises that copy.
lib_all="$tmp/lib-all.txt"
(
  # shellcheck source=../bin/lib/skills.sh
  source "$SRC/bin/lib/skills.sh"
  llmctx_bundle_skills "$SRC" all "$lib_all"
) || fail "the library could not resolve the all bundle"
grep -qx codebase-design "$lib_all" || fail "the library's all bundle lost an ordinary skill"
while IFS= read -r skill; do
  [ -n "$skill" ] || continue
  grep -qx "$skill" "$lib_all" &&
    fail "the library's all bundle still contains metered skill '$skill'"
done < <(metered_members)

# --- per-account bundles ------------------------------------------------------
# Selection precedence is shared by installer and doctor through this resolver.
resolver_config="$tmp/resolver.gitconfig"
test_config="$GIT_CONFIG_GLOBAL"
GIT_CONFIG_GLOBAL="$resolver_config"
export GIT_CONFIG_GLOBAL
source "$SRC/bin/lib/skills.sh"
git config --global llmctx.skillBundle global-choice
git config --global llmctx.skillBundle.shared legacy-choice
git config --global llmctx.skillBundle.claude.shared.value claude-choice
git config --global llmctx.skillBundle.codex.shared.value codex-choice
[[ "$(llmctx_bundle_selection claude shared)" == claude-choice ]] || fail "qualified Claude key lost precedence"
[[ "$(llmctx_bundle_selection codex shared)" == codex-choice ]] || fail "qualified Codex key lost precedence"
[[ "$(llmctx_bundle_selection claude shared legacy-cli)" == legacy-cli ]] || fail "CLI bundle did not win"
git config --global --unset llmctx.skillBundle.claude.shared.value
[[ "$(llmctx_bundle_selection claude shared)" == legacy-choice ]] || fail "legacy Claude selection was not preserved"
[[ "$(llmctx_bundle_selection codex other)" == global-choice ]] || fail "global selection was not the fallback"
git config --global --unset llmctx.skillBundle.shared
[[ "$(llmctx_bundle_selection claude shared)" == global-choice ]] || fail "legacy key affected default resolution unexpectedly"
git config --global --unset llmctx.skillBundle
[[ "$(llmctx_bundle_selection claude shared)" == default ]] || fail "default selection did not apply"
git config --global llmctx.skillBundle core
[[ "$(llmctx_bundle_selection claude shared "" "$tmp/missing-bundles.conf")" == core ]] ||
  fail "an explicit global selection was changed when the catalogue was missing"
git config --global llmctx.skillBundle.codex.1.value fintech
[[ "$(llmctx_bundle_selection codex 1)" == fintech ]] || fail "numeric Codex account key did not resolve"
git config --global --unset llmctx.skillBundle.codex.1.value
# Numeric/underscore account subsections cannot be queried as legacy variables.
git config --global --unset llmctx.skillBundle
for resolver_account in 1 team_one; do
  [[ "$(llmctx_bundle_selection claude "$resolver_account")" == default ]] || fail "invalid legacy key blocked fallback"
  git config --global "llmctx.skillBundle.claude.$resolver_account.value" core
  [[ "$(llmctx_bundle_selection claude "$resolver_account")" == core ]] || fail "qualified subsection did not resolve"
  git config --global --unset "llmctx.skillBundle.claude.$resolver_account.value"
done
[[ "$(llmctx_bundle_selection claude 1 "" "$tmp/missing-catalogue")" == all ]] || fail "implicit missing-catalogue fallback changed"
for resolver_key in llmctx.skillBundle llmctx.skillBundle.shared llmctx.skillBundle.claude.shared.value; do
  git config --global "$resolver_key" ''
  if llmctx_bundle_selection claude shared >/dev/null 2>&1; then
    fail "empty $resolver_key fell back"
  fi
  git config --global --unset "$resolver_key"
done
GIT_CONFIG_GLOBAL="$test_config"
export GIT_CONFIG_GLOBAL

# One machine runs accounts with different needs. A single global key would let
# a plain install re-apply one account's choice to every other account.
pahome="$tmp/per-account-home"
mkdir -p "$pahome"
acme_dir="$pahome/.claude-acme"
git config --global --add llmctx.claudeAccount "acme=$acme_dir"
git config --global llmctx.skillBundle core
git config --global llmctx.skillBundle.claude.acme.value fintech

HOME="$pahome" "$SRC/bin/skills-install.sh" >/dev/null 2>&1 ||
  fail "per-account install failed"
[ -d "$pahome/.claude/skills/codebase-design" ] ||
  fail "default account did not get the global bundle"
[ -d "$pahome/.claude/skills/review-kyc-aml" ] &&
  fail "default account picked up the acme bundle"
[ -d "$acme_dir/skills/review-kyc-aml" ] ||
  fail "acme account did not get its own bundle"
[ -d "$acme_dir/skills/codebase-design" ] &&
  fail "acme account fell back to the global bundle"

# An explicit --bundle still wins for every target.
HOME="$pahome" "$SRC/bin/skills-install.sh" --bundle website >/dev/null 2>&1 ||
  fail "--bundle override failed"
[ -d "$acme_dir/skills/review-product-ux" ] ||
  fail "--bundle did not override the per-account key"

# A typo in one account's key must change nothing anywhere.
git config --global llmctx.skillBundle.claude.acme.value nope
before="$(find "$pahome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
if HOME="$pahome" "$SRC/bin/skills-install.sh" >/dev/null 2>&1; then
  fail "an unknown per-account bundle was accepted"
fi
[ "$before" = "$(find "$pahome/.claude/skills" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')" ] ||
  fail "an unknown per-account bundle pruned another account"

git config --global --unset llmctx.skillBundle.claude.acme.value
git config --global --unset llmctx.skillBundle
git config --global --unset-all llmctx.claudeAccount

# A skill directory is hashed with one hasher call, and the result is the same
# as hashing each file on its own. The reference below is the per-file form.
hash_reference() {
  local source_dir="$1" file
  (
    cd "$source_dir" || exit 1
    find . -type f ! -name "$LLMCTX_SKILL_MARKER_NAME" -print | LC_ALL=C sort |
      while IFS= read -r file; do
        printf '%s\n' "$file"
        llmctx_skill_hash_file "$file"
      done
  ) | llmctx_skill_hash_stream
}
# Output and exit status of the real function ($3 empty) or the reference, in
# the shell $1, with the options the installers run under.
hash_with() {
  local out status=0 run=llmctx_skill_hash
  [[ -z "${3:-}" ]] || run=hash_reference
  out="$("$1" -c 'set -euo pipefail; source "$1/bin/lib/skills.sh"; '"$(declare -f hash_reference)"'; "$3" "$2"' _ "$SRC" "$2" "$run" 2>/dev/null)" || status=$?
  printf '%s\n%s\n' "$status" "$out"
}
hashdirs="$tmp/hashdirs"
mkdir -p "$hashdirs/normal/sub/deeper" "$hashdirs/spaces/a dir" "$hashdirs/backslash" "$hashdirs/empty" "$hashdirs/marker"
printf 'one\n' >"$hashdirs/normal/SKILL.md"
printf 'two\n' >"$hashdirs/normal/sub/b.txt"
printf 'three\n' >"$hashdirs/normal/sub/deeper/c.txt"
printf 'x\n' >"$hashdirs/spaces/with space.md"
printf 'y\n' >"$hashdirs/spaces/a dir/two  spaces.md"
printf 'z\n' >"$hashdirs/spaces/-dash.md"
printf 'm\n' >"$hashdirs/marker/SKILL.md"
printf '{}\n' >"$hashdirs/marker/$LLMCTX_SKILL_MARKER_NAME"
printf 'bs\n' >"$hashdirs/backslash/a\\b.md"
printf 'ok\n' >"$hashdirs/backslash/plain.md"
hash_cases="normal spaces backslash empty marker"
mkdir "$hashdirs/newline_dir"
if printf 'nl\n' >"$hashdirs/newline_dir/new"$'\n'"line.md" 2>/dev/null; then
  printf 'k\n' >"$hashdirs/newline_dir/plain.md"
  hash_cases="$hash_cases newline_dir"
fi
for hash_shell in bash /bin/bash; do
  [[ -x "$(command -v "$hash_shell")" ]] || continue
  for hash_case in $hash_cases; do
    [[ "$(hash_with "$hash_shell" "$hashdirs/$hash_case")" == "$(hash_with "$hash_shell" "$hashdirs/$hash_case" ref)" ]] ||
      fail "$hash_shell: skill hash of $hash_case differs from the per-file hash"
  done
done

# Inputs the per-file form handles in its own way keep its hash and exit
# status: a newline piece a hasher reads as an option or as stdin, and a
# subdirectory find cannot read. The unreadable mode is undone before asserting.
mkdir -p "$hashdirs/newline_dash" "$hashdirs/newline_stdin" "$hashdirs/unreadable/locked"
if printf 'o\n' >"$hashdirs/newline_dash/x"$'\n'"-c" 2>/dev/null &&
  printf 'p\n' >"$hashdirs/newline_stdin/x"$'\n'"-" 2>/dev/null; then
  printf 'c\n' >"$hashdirs/newline_dash/-c"
  hash_odd="newline_dash newline_stdin"
else
  hash_odd=""
fi
printf 'u\n' >"$hashdirs/unreadable/SKILL.md"
printf 'l\n' >"$hashdirs/unreadable/locked/hidden.md"
chmod 000 "$hashdirs/unreadable/locked"
hash_odd_failures=""
for hash_shell in bash /bin/bash; do
  [[ -x "$(command -v "$hash_shell")" ]] || continue
  for hash_case in $hash_odd unreadable; do
    [[ "$(hash_with "$hash_shell" "$hashdirs/$hash_case" </dev/null)" == "$(hash_with "$hash_shell" "$hashdirs/$hash_case" ref </dev/null)" ]] ||
      hash_odd_failures="$hash_odd_failures $hash_shell:$hash_case"
  done
done
chmod 755 "$hashdirs/unreadable/locked"
[[ -z "$hash_odd_failures" ]] ||
  fail "skill hash or exit status differs from the per-file form for:$hash_odd_failures"

# More files than one hasher call takes still hash the same.
mkdir "$hashdirs/many"
for n in $(seq 1 700); do printf '%s\n' "$n" >"$hashdirs/many/file $n.txt"; done
for hash_shell in bash /bin/bash; do
  [[ "$(hash_with "$hash_shell" "$hashdirs/many")" == "$(hash_with "$hash_shell" "$hashdirs/many" ref)" ]] ||
    fail "$hash_shell: skill hash of a large directory differs from the per-file hash"
done

# The batch path runs the hasher once for the directory plus once for the
# stream, not once per file.
hasher=shasum
command -v shasum >/dev/null 2>&1 || hasher=sha256sum
mkdir -p "$tmp/hasher-shim"
printf '#!/bin/sh\necho x >>"%s/hasher-calls"\nexec "%s" "$@"\n' "$tmp" "$(command -v "$hasher")" >"$tmp/hasher-shim/$hasher"
chmod +x "$tmp/hasher-shim/$hasher"
: >"$tmp/hasher-calls"
PATH="$tmp/hasher-shim:$PATH" hash_with bash "$hashdirs/normal" >/dev/null
[[ "$(wc -l <"$tmp/hasher-calls" | tr -d ' ')" -eq 2 ]] ||
  fail "hashing three files started $(wc -l <"$tmp/hasher-calls" | tr -d ' ') hashers"

echo "skill install tests: passed"
