#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-skill-targets.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
fixture="$tmp/source"
mkdir -p "$fixture/bin/lib" "$fixture/skills/owned" "$fixture/skills/extra"
cp "$SRC/bin/skills-install.sh" "$fixture/bin/"
cp "$SRC/bin/lib/skills.sh" "$SRC/bin/lib/accounts.sh" "$fixture/bin/lib/"
printf '%s\n' '# Owned skill' >"$fixture/skills/owned/SKILL.md"
printf '%s\n' '# Extra skill' >"$fixture/skills/extra/SKILL.md"
printf '%s\n' 'default|owned' 'expanded|+default' 'expanded|extra' 'equivalent|extra' 'equivalent|owned' 'equivalent|owned' 'equivalent|missing' >"$fixture/skills/bundles.conf"
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME
source "$SRC/bin/lib/skills.sh"

fail() {
  echo "skill targets test failed: $*" >&2
  exit 1
}

snapshot() {
  local target entry
  for target in "$HOME/.claude" "$HOME/.codex" "$shared"; do
    if [[ ! -e "$target" && ! -L "$target" ]]; then
      printf 'absent: %s\n' "$target"
      continue
    fi
    find "$target" -print | LC_ALL=C sort | while IFS= read -r entry; do
      ls -id "$entry"
      if [[ -L "$entry" ]]; then
        readlink "$entry"
      elif [[ -f "$entry" ]]; then
        llmctx_skill_hash_file "$entry"
      fi
    done
  done
}

# On a case-insensitive filesystem, existing account homes can alias while
# their skills directories are still absent. No earlier account may be created.
export HOME="$tmp/case-home"
shared="$tmp/StockShared"
case_alias="$tmp/stockshared"
mkdir -p "$shared"
if [[ "$shared" -ef "$case_alias" ]]; then
  git config --global llmctx.claudeAccount "team=$shared"
  git config --global llmctx.codexAccount "team=$case_alias"
  git config --global llmctx.skillBundle.claude.team.value all
  git config --global llmctx.skillBundle.codex.team.value default
  for install_mode in copy dev; do
    install_args=(--account=)
    [[ "$install_mode" != dev ]] || install_args+=(--dev)
    snapshot >"$tmp/before"
    if "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/conflict.log" 2>&1; then
      fail "conflicting case aliases with absent skills were accepted in $install_mode mode"
    fi
    snapshot >"$tmp/after"
    cmp -s "$tmp/before" "$tmp/after" || fail 'rejected case aliases changed destinations'
  done
else
  echo 'skill targets: case-alias scenario requires a case-insensitive filesystem'
fi

# Equivalent selections also work when the first home is a dangling symlink.
# Exercise both account orders from absent targets in each installation mode.
for install_mode in copy dev; do
  for account_order in alias-first actual-first; do
    export HOME="$tmp/equivalent-$install_mode-$account_order-home"
    shared="$tmp/equivalent-$install_mode-$account_order-actual"
    alias_home="$tmp/equivalent-$install_mode-$account_order-alias"
    ln -s "${shared##*/}" "$alias_home"
    if [[ "$account_order" == alias-first ]]; then
      git config --global llmctx.claudeAccount "team=$alias_home"
      git config --global llmctx.codexAccount "team=$shared"
    else
      git config --global llmctx.claudeAccount "team=$shared"
      git config --global llmctx.codexAccount "team=$alias_home"
    fi
    git config --global llmctx.skillBundle.claude.team.value all
    git config --global llmctx.skillBundle.codex.team.value expanded
    install_args=(--account=)
    [[ "$install_mode" != dev ]] || install_args+=(--dev)
    "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/equivalent.log" 2>&1 ||
      fail "equivalent absent targets failed in $install_mode mode with $account_order"
    [[ -L "$alias_home" && "$(readlink "$alias_home")" == "${shared##*/}" &&
    "$alias_home/skills" -ef "$shared/skills" ]] || fail 'equivalent install changed the home alias'
    for skill in owned extra; do
      if [[ "$install_mode" == dev ]]; then
        [[ -L "$shared/skills/$skill" ]] || fail 'absent target did not receive development links'
      else
        [[ -f "$shared/skills/$skill/.llmctx-managed.json" && ! -L "$shared/skills/$skill" ]] ||
          fail 'absent target did not receive managed copies'
      fi
    done
  done
done

# Conflicting cross-provider selections must fail before even an earlier,
# previously absent default account is created or an existing target changes.
export HOME="$tmp/exact-home"
shared="$tmp/exact-shared"
git config --global llmctx.claudeAccount "team=$shared"
git config --global llmctx.codexAccount "team=$shared"
"$fixture/bin/skills-install.sh" --account team --bundle all >/dev/null
mkdir -p "$shared/skills/local"
printf '%s\n' 'keep me' >"$shared/skills/local/owner.txt"
git config --global llmctx.skillBundle.claude.team.value all
git config --global llmctx.skillBundle.codex.team.value default
snapshot >"$tmp/before"
if "$fixture/bin/skills-install.sh" >"$tmp/conflict.log" 2>&1; then
  fail 'conflicting exact targets were accepted'
fi
snapshot >"$tmp/after"
cmp -s "$tmp/before" "$tmp/after" || fail 'rejected exact targets changed destinations'
for detail in claude/team codex/team "$shared/skills"; do
  grep -Fq "$detail" "$tmp/conflict.log" || fail "diagnostic omits $detail"
done

# A skills-directory symlink is the same physical target even when the account
# homes differ. Rejection also preserves an earlier existing default account.
export HOME="$tmp/symlink-home"
shared="$tmp/symlink-shared"
alias_home="$tmp/symlink-alias"
git config --global llmctx.claudeAccount "team=$shared"
git config --global llmctx.codexAccount "team=$alias_home"
"$fixture/bin/skills-install.sh" --account team --bundle all >/dev/null
"$fixture/bin/skills-install.sh" --account default --bundle all >/dev/null
mkdir -p "$alias_home"
ln -s "$shared/skills" "$alias_home/skills"
snapshot >"$tmp/before"
if "$fixture/bin/skills-install.sh" --dev >"$tmp/conflict.log" 2>&1; then
  fail 'conflicting symlink targets were accepted'
fi
snapshot >"$tmp/after"
cmp -s "$tmp/before" "$tmp/after" || fail 'rejected symlink targets changed destinations'
[[ "$(readlink "$alias_home/skills")" == "$shared/skills" ]] || fail 'rejection changed the target symlink'
for detail in claude/team codex/team "$shared/skills" "$alias_home/skills"; do
  grep -Fq "$detail" "$tmp/conflict.log" || fail "diagnostic omits $detail"
done

# Different bundle spellings, duplicate members and unavailable members do not
# conflict when the resolved skill names agree. Each independent default keeps
# its own smaller selection, and unmanaged content survives both install modes.
mkdir -p "$shared/skills/local"
printf '%s\n' 'keep me' >"$shared/skills/local/owner.txt"
for install_mode in copy dev; do
  install_args=(--account=)
  if [[ "$install_mode" == dev ]]; then
    install_args+=(--dev)
    git config --global llmctx.skillBundle.claude.team.value expanded,default
    git config --global llmctx.skillBundle.codex.team.value equivalent
  else
    git config --global llmctx.skillBundle.claude.team.value all
    git config --global llmctx.skillBundle.codex.team.value expanded
  fi
  "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/equivalent.log" 2>&1 ||
    fail "equivalent selections failed in $install_mode mode"
  for skill in owned extra; do
    if [[ "$install_mode" == dev ]]; then
      [[ -L "$shared/skills/$skill" ]] || fail 'equivalent selections did not install development links'
    else
      [[ -f "$shared/skills/$skill/.llmctx-managed.json" && ! -L "$shared/skills/$skill" ]] ||
        fail 'equivalent selections did not install managed copies'
    fi
  done
  [[ "$(cat "$shared/skills/local/owner.txt")" == 'keep me' ]] || fail 'equivalent install changed unmanaged content'
  [[ ! -e "$shared/skills/missing" ]] || fail 'unavailable member was installed'
  [[ -e "$HOME/.claude/skills/owned" && ! -e "$HOME/.claude/skills/extra" &&
    -e "$HOME/.codex/skills/owned" && ! -e "$HOME/.codex/skills/extra" ]] ||
    fail 'shared targets changed independent default selections'
done
[[ "$(git config --global llmctx.skillBundle.claude.team.value)" == expanded,default &&
"$(git config --global llmctx.skillBundle.codex.team.value)" == equivalent ]] ||
  fail 'installation rewrote independent account selections'

# A relative symlink to an absent parent still identifies the future target.
# Rejection must not create any part of that path or either default home.
export HOME="$tmp/absent-home"
shared="$tmp/absent-shared/nested"
alias_home="$tmp/absent-alias/nested"
ln -s absent-shared "$tmp/absent-alias"
git config --global llmctx.claudeAccount "team=$shared"
git config --global llmctx.codexAccount "team=$alias_home"
git config --global llmctx.skillBundle.claude.team.value all
git config --global llmctx.skillBundle.codex.team.value default
for install_mode in copy dev; do
  install_args=(--account=)
  [[ "$install_mode" != dev ]] || install_args+=(--dev)
  snapshot >"$tmp/before"
  if "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/conflict.log" 2>&1; then
    fail "conflicting absent symlink targets were accepted in $install_mode mode"
  fi
  snapshot >"$tmp/after"
  cmp -s "$tmp/before" "$tmp/after" || fail 'rejected absent targets changed destinations'
  [[ ! -e "$tmp/absent-shared" ]] || fail 'rejection created an absent ancestor'
  [[ "$(readlink "$tmp/absent-alias")" == absent-shared ]] || fail 'rejection changed the dangling alias'
done

# Explicit account selection remains Claude-only, so an unselected Codex
# account with a different bundle cannot block a valid install.
"$fixture/bin/skills-install.sh" --account team >/dev/null
[[ -f "$shared/skills/extra/.llmctx-managed.json" && ! -e "$HOME/.claude" && ! -e "$HOME/.codex" ]] ||
  fail 'narrow account selection changed its target scope'

echo 'skill targets tests passed'
