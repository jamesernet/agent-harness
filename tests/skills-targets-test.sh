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

# Accepted account paths containing .. remain usable through their original
# spelling even when the preceding component does not exist before installation.
for install_mode in copy dev; do
  export HOME="$tmp/dotdot-$install_mode-home"
  dotdot_home="$tmp/dotdot-$install_mode/missing/../actual"
  git config --global llmctx.claudeAccount "team=$dotdot_home"
  install_args=(--account team --bundle expanded)
  [[ "$install_mode" != dev ]] || install_args+=(--dev)
  "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/dotdot.log" 2>&1 ||
    fail "account path containing missing/.. failed in $install_mode mode"
  [[ -d "$dotdot_home/skills" ]] || fail 'original account spelling is unusable'
  if [[ "$install_mode" == dev ]]; then
    [[ -L "$dotdot_home/skills/extra" ]] || fail 'dotdot path did not receive development links'
  else
    [[ -f "$dotdot_home/skills/extra/.llmctx-managed.json" ]] || fail 'dotdot path did not receive managed copies'
  fi
done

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
  # Case-sensitive storage must retain two independent selections instead.
  git config --global llmctx.claudeAccount "team=$shared"
  git config --global llmctx.codexAccount "team=$case_alias"
  git config --global llmctx.skillBundle.claude.team.value all
  git config --global llmctx.skillBundle.codex.team.value default
  for install_mode in copy dev; do
    install_args=(--account=)
    [[ "$install_mode" != dev ]] || install_args+=(--dev)
    "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/case-sensitive.log" 2>&1 ||
      fail 'distinct spellings on case-sensitive storage were rejected'
    [[ -e "$shared/skills/extra" && -e "$case_alias/skills/owned" &&
      ! -e "$case_alias/skills/extra" ]] || fail 'case-sensitive selections were conflated'
  done
fi

# Bash case folding is not filesystem identity. Exercise inherited nocasematch
# with names that Bash folds but the host filesystem keeps independent.
printf '%s\n' 'shopt -s nocasematch' >"$tmp/nocasematch-startup"
for install_mode in copy dev; do
  install_args=(--account=)
  [[ "$install_mode" != dev ]] || install_args+=(--dev)
  git config --global llmctx.skillBundle.claude.team.value all
  git config --global llmctx.skillBundle.codex.team.value default
  export HOME="$tmp/nocasematch-path-$install_mode-home"
  nocase_left="$tmp/nocasematch-path-$install_mode/Upper"
  nocase_right="$tmp/nocasematch-path-$install_mode/upper"
  mkdir -p "$nocase_left" "$nocase_right"
  if [[ "$nocase_left" -ef "$nocase_right" ]]; then
    nocase_left="$tmp/nocasematch-path-$install_mode/İ"
    nocase_right="$tmp/nocasematch-path-$install_mode/i"
    mkdir -p "$nocase_left" "$nocase_right"
  fi
  if [[ ! "$nocase_left" -ef "$nocase_right" ]] &&
    BASH_ENV="$tmp/nocasematch-startup" "$BASH" -c '[[ "$1" == "$2" ]]' _ "$nocase_left" "$nocase_right"; then
    git config --global llmctx.claudeAccount "team=$nocase_left"
    git config --global llmctx.codexAccount "team=$nocase_right"
    BASH_ENV="$tmp/nocasematch-startup" "$BASH" "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/nocasematch-distinct.log" 2>&1 ||
      fail "distinct physical targets were conflated by inherited nocasematch in $install_mode mode"
    [[ -e "$nocase_left/skills/extra" && -e "$nocase_right/skills/owned" &&
      ! -e "$nocase_right/skills/extra" ]] || fail 'nocasematch changed independent selections'
    printf 'nocasematch distinct paths (%s): passed\n' "$install_mode"
  else
    echo "skip: distinct nocasematch paths unavailable in $install_mode mode"
  fi

  # Some case-insensitive filesystems alias Σ/ς where Bash does not. Distinct
  # absent İ/i suffixes then reach the suffix comparison instead of path equality.
  export HOME="$tmp/nocasematch-suffix-$install_mode-home"
  nocase_parent="$tmp/nocasematch-suffix-$install_mode/Σ"
  nocase_parent_alias="$tmp/nocasematch-suffix-$install_mode/ς"
  nocase_left="$nocase_parent/İ"
  nocase_right="$nocase_parent_alias/i"
  mkdir -p "$nocase_parent" "$nocase_left"
  if [[ "$nocase_parent" -ef "$nocase_parent_alias" && ! "$nocase_left" -ef "$nocase_right" ]] &&
    BASH_ENV="$tmp/nocasematch-startup" "$BASH" -c '[[ "$1" != "$2" && "$3" == "$4" ]]' _ \
      "$nocase_parent" "$nocase_parent_alias" İ/skills i/skills; then
    rmdir "$nocase_left"
    git config --global llmctx.claudeAccount "team=$nocase_left"
    git config --global llmctx.codexAccount "team=$nocase_right"
    BASH_ENV="$tmp/nocasematch-startup" "$BASH" "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/nocasematch-suffix.log" 2>&1 ||
      fail "non-aliasing absent suffixes were conflated by inherited nocasematch in $install_mode mode"
    [[ -e "$nocase_left/skills/extra" && -e "$nocase_right/skills/owned" &&
      ! -e "$nocase_right/skills/extra" ]] || fail 'suffix probe conflated independent selections'
    printf 'nocasematch absent suffixes (%s): passed\n' "$install_mode"
  else
    echo "skip: filesystem/Bash suffix case-folding fixture unavailable in $install_mode mode"
  fi
done

# Neither spelling of an account home needs to exist for them to alias on a
# case-insensitive filesystem. Preflight must not create either spelling.
if [[ "$shared" -ef "$case_alias" ]]; then
  export HOME="$tmp/absent-case-home"
  shared="$tmp/AbsentShared"
  case_alias="$tmp/absentshared"
  git config --global llmctx.claudeAccount "team=$shared"
  git config --global llmctx.codexAccount "team=$case_alias"
  for install_mode in copy dev; do
    install_args=(--account=)
    [[ "$install_mode" != dev ]] || install_args+=(--dev)
    snapshot >"$tmp/before"
    if "$fixture/bin/skills-install.sh" "${install_args[@]}" >"$tmp/conflict.log" 2>&1; then
      fail "conflicting absent case aliases were accepted in $install_mode mode"
    fi
    snapshot >"$tmp/after"
    cmp -s "$tmp/before" "$tmp/after" || fail 'rejected absent case aliases changed destinations'
    [[ ! -e "$shared" && ! -e "$case_alias" ]] || fail 'preflight created an absent home'
  done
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

# Never place a case probe inside another selected destination. If equality
# cannot be established safely, reject before changing that destination.
export HOME="$tmp/unsafe-probe-home"
shared="$HOME/.claude/skills"
mkdir -p "$shared/local"
printf '%s\n' 'keep me' >"$shared/local/owner.txt"
git config --global llmctx.claudeAccount "team=$shared/Upper"
git config --global llmctx.codexAccount "team=$shared/Lower"
git config --global llmctx.skillBundle.claude.team.value all
git config --global llmctx.skillBundle.codex.team.value default
snapshot >"$tmp/before"
if "$fixture/bin/skills-install.sh" >"$tmp/unsafe-probe.log" 2>&1; then
  fail 'unsafe probe location was accepted'
fi
snapshot >"$tmp/after"
cmp -s "$tmp/before" "$tmp/after" || fail 'unsafe probe refusal changed destinations'
grep -Fq 'cannot safely compare' "$tmp/unsafe-probe.log" || fail 'unsafe probe refusal lacked a diagnostic'
[[ -z "$(find "$tmp" -name '.llmctx-target-probe.*' -print)" ]] || fail 'preflight left a probe behind'

echo 'skill targets tests passed'
