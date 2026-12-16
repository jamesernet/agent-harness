#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# The lint reads the tree around its own location, so it runs against a fixture
# tree of the smallest shape it accepts: one owned skill, one vendored skill,
# and a bundles.conf that uses every member shape (a skill, a vendored skill,
# and a +bundle inclusion).
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-lint-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source"
mkdir -p "$fixture/bin" "$fixture/tests" "$fixture/skills/owned" "$fixture/vendor/vendored"
cp "$SRC/bin/lint-skills.sh" "$fixture/bin/"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
printf '%s\n' '# Vendored skill' >"$fixture/vendor/vendored/SKILL.md"
bundles="$fixture/skills/bundles.conf"
reset_bundles() {
  printf '%s\n' '# comment line' 'core|owned' '' 'website|+core' 'website|vendored' >"$bundles"
}

fail() {
  echo "lint-skills test failed: $*" >&2
  exit 1
}
# lint runs the fixture's copy and leaves its output in $out and its status in $rc.
lint() {
  rc=0
  out="$(bash "$fixture/bin/lint-skills.sh" 2>&1)" || rc=$?
}

# 1. The fixture passes: a skill, a vendored skill and a +bundle inclusion are
#    all members a bundle may name.
reset_bundles
lint
[ "$rc" -eq 0 ] || fail "the fixture tree did not pass lint: $out"
grep -q 'lint: all skills and agents OK' <<<"$out" || fail "lint passed without saying so: $out"

# 2. A bundle line naming a skill that ships nowhere fails, naming the bundle
#    and the member. This is the line a skill removal leaves behind; the
#    installer only warns about it, on the user's machine.
reset_bundles
printf '%s\n' 'metered|plan-to-video' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "a bundle line naming a missing skill passed lint: $out"
grep -q 'bundle "metered" names "plan-to-video"' <<<"$out" ||
  fail "the missing skill was not reported by bundle and name: $out"

# 3. A +bundle that no line defines fails the same way. The installer expands
#    it to nothing without a word.
reset_bundles
printf '%s\n' 'webapp|+nope' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "an inclusion of an undefined bundle passed lint: $out"
grep -q 'bundle "webapp" includes "+nope"' <<<"$out" ||
  fail "the undefined bundle was not reported by bundle and name: $out"

# 4. The other direction still holds: an owned skill in no bundle fails.
reset_bundles
printf '%s\n' '# comment line' 'website|vendored' >"$bundles"
lint
[ "$rc" -ne 0 ] || fail "an owned skill in no bundle passed lint: $out"
grep -q 'owned: in no bundle' <<<"$out" || fail "the unbundled skill was not reported: $out"

# 5. The message carries the line, so two identical stale lines are told apart.
#    The fixture is five lines, so an appended line is line 6.
reset_bundles
printf '%s\n' 'metered|plan-to-video' >>"$bundles"
lint
grep -q 'skills/bundles.conf:6: bundle "metered"' <<<"$out" ||
  fail "the stale line was not reported with its line number: $out"

# 6. The passing fixture's shapes are live, not skipped: the vendored member
#    fails once its SKILL.md is gone, and the +core inclusion fails once no
#    line defines core any more (owned stays bundled, under another name).
reset_bundles
rm "$fixture/vendor/vendored/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a vendored member with no SKILL.md passed lint: $out"
grep -q 'bundle "website" names "vendored"' <<<"$out" || fail "the vendored member was not checked: $out"
printf '%s\n' '# Vendored skill' >"$fixture/vendor/vendored/SKILL.md"
printf '%s\n' '# comment line' 'kore|owned' 'website|+core' 'website|vendored' >"$bundles"
lint
[ "$rc" -ne 0 ] || fail "an inclusion of a bundle that was renamed away passed lint: $out"
grep -q 'bundle "website" includes "+core"' <<<"$out" || fail "the +core inclusion was not checked: $out"

# 7. A bundle name the installer cannot match -- indented, or empty -- fails,
#    because llmctx_bundle_expand compares the name exactly and skips the line.
reset_bundles
printf '%s\n' '  core|owned' '|owned' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "a bundle name the installer never matches passed lint: $out"
grep -q 'bundle name "  core" is not \[a-z0-9-\]' <<<"$out" || fail "the indented bundle name was not reported: $out"
grep -q 'bundle name "" is not \[a-z0-9-\]' <<<"$out" || fail "the empty bundle name was not reported: $out"

# 8. The +bundle name is compared as a string, not a pattern: +web.site is
#    undefined although "web.site" would match "website" as a regex.
reset_bundles
printf '%s\n' 'webapp|+web.site' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "+web.site passed lint by matching website as a pattern: $out"
grep -q 'bundle "webapp" includes "+web.site"' <<<"$out" || fail "the near-miss inclusion was not reported: $out"

# 9. all is computed by the installer, never read from this file: a line that
#    defines it is dead, and an inclusion of it expands to nothing.
reset_bundles
printf '%s\n' 'all|owned' 'webapp|+all' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "defining or including all passed lint: $out"
grep -q 'bundle "all" is computed by skills-install.sh' <<<"$out" || fail "the all definition line was not reported: $out"
grep -q 'bundle "webapp" includes "+all", which is computed' <<<"$out" || fail "the +all inclusion was not reported: $out"

# 10. A dollar sign before a digit in SKILL.md is not text: invoked with
#     arguments, the skill loader replaces "$0" with the first argument word,
#     which turned "~$0.023/s" into "~Animate.023/s". The line is reported by
#     number; a dollar before anything else ("$HOME", "US $") passes.
reset_bundles
printf '%s\n' 'Costs ~$0.07/s at 720p.' 'Uses $HOME and $ARGUMENTS.' >>"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a dollar-digit in SKILL.md passed lint: $out"
grep -q 'owned: line 6: "\$0"' <<<"$out" || fail "the dollar-digit was not reported with its line: $out"
grep -q 'line 7' <<<"$out" && fail "\$HOME or \$ARGUMENTS was reported: $out"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"

# A skill's effort must be a level the loader knows; an unknown one is ignored
# at load time, so the skill runs at the session's level without a word.
reset_bundles
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'effort: xhigh' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -eq 0 ] || fail "a skill with a valid effort did not pass lint: $out"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'effort: extreme' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a skill with an unknown effort passed lint: $out"
grep -q 'effort "extreme" is not low|medium|high|xhigh|max' <<<"$out" ||
  fail "the unknown skill effort was not reported: $out"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"

# 11. A renamed skill can leave its directory behind holding only ignored
#     bytecode. Outside a work tree that directory is still reported, so a
#     copied tree is checked as before.
reset_bundles
mkdir -p "$fixture/skills/stale/scripts/__pycache__"
printf 'bytecode\n' >"$fixture/skills/stale/scripts/__pycache__/gate.cpython-315.pyc"
lint
[ "$rc" -ne 0 ] || fail "outside a work tree, a directory without SKILL.md passed lint: $out"
grep -q 'stale: missing SKILL.md' <<<"$out" || fail "outside a work tree, the missing SKILL.md was not reported: $out"

# 11b. A copy nested in another repository's ignored directory is still a copy:
#      the outer repository's ignore rules must not decide what lint skips.
printf '%s\n' 'draft' >"$fixture/skills/stale/notes.md"
git -C "$tmp" init -q
printf '%s\n' 'source/' >"$tmp/.gitignore"
lint
[ "$rc" -ne 0 ] || fail "a copy inside another repository's ignored directory skipped a started skill: $out"
grep -q 'stale: missing SKILL.md' <<<"$out" || fail "the nested copy's started skill was not reported: $out"
rm -rf -- "${tmp:?}/.git" "${tmp:?}/.gitignore" "${fixture:?}/skills/stale/notes.md"

# 12. Inside a work tree, a directory holding only ignored files is not a skill
#     anyone is writing, so lint skips it rather than blocking the commit hook.
git -C "$fixture" init -q
printf '%s\n' '__pycache__/' >"$fixture/.gitignore"
lint
[ "$rc" -eq 0 ] || fail "a directory holding only ignored bytecode failed lint: $out"

# 13. A file that is not ignored means someone started a skill and did not
#     finish it, tracked or not, so the missing SKILL.md is reported again.
printf '%s\n' 'draft' >"$fixture/skills/stale/notes.md"
lint
[ "$rc" -ne 0 ] || fail "a started skill without SKILL.md passed lint in a work tree: $out"
grep -q 'stale: missing SKILL.md' <<<"$out" || fail "the unfinished skill was not reported: $out"
rm -rf -- "${fixture:?}/skills/stale" "${fixture:?}/.git" "${fixture:?}/.gitignore"

# 14. Slash-only is a Claude Code key that Codex does not read: Codex hides a
#     skill from the model only when the skill ships agents/openai.yaml with
#     policy.allow_implicit_invocation: false. A slash-only skill without that
#     sidecar is offered to the model in every Codex session, so it fails, by
#     name; with the sidecar it passes.
reset_bundles
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: true' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill with no Codex sidecar passed lint: $out"
grep -q 'lint: owned: slash-only .*agents/openai.yaml does not set policy.allow_implicit_invocation: false' <<<"$out" ||
  fail "the slash-only skill with no Codex sidecar was not reported by name: $out"
# A comment after the value leaves the skill just as slash-only.
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: true # typed, never inferred' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill whose key carries a comment passed lint with no Codex sidecar: $out"
mkdir -p "$fixture/skills/owned/agents"
printf '%s\n' 'policy:' '  allow_implicit_invocation: false' >"$fixture/skills/owned/agents/openai.yaml"
lint
[ "$rc" -eq 0 ] || fail "a slash-only skill with its Codex sidecar did not pass lint: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"

# 15. The other direction: a sidecar that turns implicit invocation off on a
#     skill that is not slash-only hides it from the model in Codex while
#     Claude Code still offers it. The two disagree, so it fails, by name.
reset_bundles
mkdir -p "$fixture/skills/owned/agents"
printf '%s\n' 'policy:' '  allow_implicit_invocation: false' >"$fixture/skills/owned/agents/openai.yaml"
lint
[ "$rc" -ne 0 ] || fail "a Codex sidecar on a skill that is not slash-only passed lint: $out"
grep -q 'lint: owned: agents/openai.yaml sets policy.allow_implicit_invocation: false but .*disable-model-invocation: true' <<<"$out" ||
  fail "the Codex sidecar on a skill that is not slash-only was not reported by name: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"

# 16. The lint does not interpret the sidecar. Codex parses the whole file and
#     drops it, without a message, when anything in it is wrong, and then
#     offers the skill to the model. Each shape below was either read as
#     hiding by a line matcher while Codex 0.177.0 listed the skill, or the
#     reverse (the review of #350). So a sidecar that carries the key is
#     accepted in one shape only, the two canonical lines with blank lines and
#     whole-line comments aside, and every other shape fails by name, on a
#     slash-only skill and on one that is not.
reset_bundles
mkdir -p "$fixture/skills/owned/agents"
sidecar="$fixture/skills/owned/agents/openai.yaml"
plain_skill() {
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
}
slash_only_skill() {
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: true' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
}
canonical=$'policy:\n  allow_implicit_invocation: false'
refused_sidecars=(
  $'interface:\n  display_name: Owned\nallow_implicit_invocation: false'
  $'allow_implicit_invocation: false'
  $'policy:\n  allow_implicit_invocation: true'
  $'policy:\n  allow_implicit_invocation: "false"'
  $'policy:\ninterface:\n  allow_implicit_invocation: false'
  $'policy:\n  allow_implicit_invocation: false # why'
  $'policy: # why\n  allow_implicit_invocation: false'
  $'---\npolicy:\n  allow_implicit_invocation: false'
  $'policy:\n    allow_implicit_invocation: false'
  $'policy:\n  allow_implicit_invocation: False'
  $'policy:\n  allow_implicit_invocation: FALSE'
  $'policy: {allow_implicit_invocation: false}'
  $'policy:\r\n  allow_implicit_invocation: false\r'
  $'policy:\n\tallow_implicit_invocation: false'
  $'policy:\n  other:\n    allow_implicit_invocation: false'
  $'policy:\n  allow_implicit_invocation: false\npolicy:\n  allow_implicit_invocation: true'
  $'policy:\n  allow_implicit_invocation: true\npolicy:\n  allow_implicit_invocation: false'
  $'policy:\n  allow_implicit_invocation: false\n  allow_implicit_invocation: true'
  $'policy:\n  allow_implicit_invocation: false#x'
  "$canonical"$'\n---\ninterface:\n  display_name: Owned'
  "$canonical"$'\ninterface:\n  display_name: "unclosed'
  "$canonical"$'\ninterface: 5'
  "$canonical"$'\ninterface:\n  short_description: Review: the queue'
  "$canonical"$'\ninterface:\n  display_name:\n    - a'
  "$canonical"$'\ndependencies:\n  tools: nope'
  "$canonical"$'\n interface:'
  "$canonical"$'\ninterface:\n  display_name: Owned'
  "$canonical"$'\n\t'
)
for body in "${refused_sidecars[@]}"; do
  printf '%s\n' "$body" >"$sidecar"
  plain_skill
  lint
  [ "$rc" -ne 0 ] || fail "a sidecar the lint cannot vouch for passed on a skill that is not slash-only: $body"
  grep -q 'lint: owned: agents/openai.yaml carries allow_implicit_invocation in a shape' <<<"$out" ||
    fail "the sidecar shape was not reported by name on a skill that is not slash-only: $body: $out"
  slash_only_skill
  lint
  [ "$rc" -ne 0 ] || fail "a sidecar the lint cannot vouch for passed on a slash-only skill: $body"
  grep -q 'lint: owned: agents/openai.yaml carries allow_implicit_invocation in a shape' <<<"$out" ||
    fail "the sidecar shape was not reported by name on a slash-only skill: $body: $out"
  # One error, the true one: the lint does not know what Codex does with it.
  ! grep -q 'so Codex offers it to the model' <<<"$out" ||
    fail "a sidecar the lint cannot vouch for was also reported as offered by Codex: $body: $out"
done
# Blank lines and whole-line comments are all the canonical shape may add.
printf '%s\n' '# Slash-only: typed, never inferred.' '' 'policy:' '    # the one key Codex reads here' '  allow_implicit_invocation: false' '' >"$sidecar"
slash_only_skill
lint
[ "$rc" -eq 0 ] || fail "the canonical sidecar with comments and blank lines did not pass on a slash-only skill: $out"
plain_skill
lint
[ "$rc" -ne 0 ] || fail "the canonical sidecar with comments passed on a skill that is not slash-only: $out"
grep -q 'lint: owned: agents/openai.yaml sets policy.allow_implicit_invocation: false but ' <<<"$out" ||
  fail "the canonical sidecar with comments was not read as hiding the skill: $out"
# A sidecar without the key hides nothing, whatever else it holds: a skill
# that is not slash-only passes with it, and a slash-only skill fails.
printf '%s\n' 'interface:' '  display_name: Owned' >"$sidecar"
lint
[ "$rc" -eq 0 ] || fail "a sidecar without the key failed a skill that is not slash-only: $out"
slash_only_skill
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill whose sidecar lacks the key passed lint: $out"
grep -q 'lint: owned: slash-only .*so Codex offers it to the model' <<<"$out" ||
  fail "a slash-only skill whose sidecar lacks the key was not reported: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
plain_skill

# 17. The frontmatter key is read in one spelling too. Whether Claude Code
#     takes True, yes or a quoted value as slash-only is not something the lint
#     can know, so any value but a bare true or false fails by name, with or
#     without a sidecar, and so does the key written twice.
reset_bundles
refused_keys=(
  'disable-model-invocation: True'
  'disable-model-invocation: TRUE'
  'disable-model-invocation: yes'
  'disable-model-invocation: "true"'
  "disable-model-invocation: 'true'"
  'disable-model-invocation: trueish'
  'disable-model-invocation: true#x'
  'disable-model-invocation:true'
  $'disable-model-invocation:\ttrue'
  'disable-model-invocation : true'
  'disable-model-invocation:'
  $'disable-model-invocation: false\ndisable-model-invocation: true'
)
for key in "${refused_keys[@]}"; do
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' "$key" '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
  lint
  [ "$rc" -ne 0 ] || fail "a slash-only key the lint cannot vouch for passed with no sidecar: $key"
  grep -q 'lint: owned: disable-model-invocation must be written once, as a bare true or false' <<<"$out" ||
    fail "the slash-only key was not reported by name: $key: $out"
  mkdir -p "$fixture/skills/owned/agents"
  printf '%s\n' "$canonical" >"$fixture/skills/owned/agents/openai.yaml"
  lint
  [ "$rc" -ne 0 ] || fail "a slash-only key the lint cannot vouch for passed with a sidecar: $key"
  grep -q 'lint: owned: disable-model-invocation must be written once, as a bare true or false' <<<"$out" ||
    fail "the slash-only key was not reported by name beside a sidecar: $key: $out"
  rm -rf -- "${fixture:?}/skills/owned/agents"
done
# A bare false is the other accepted value: not slash-only, so no sidecar is
# owed, and one that hides the skill disagrees with it.
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: false' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -eq 0 ] || fail "a skill that says it is not slash-only failed lint: $out"
# An indented key belongs to another key, so the skill is not slash-only and
# the sidecar beside it disagrees.
mkdir -p "$fixture/skills/owned/agents"
printf '%s\n' "$canonical" >"$fixture/skills/owned/agents/openai.yaml"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'metadata:' '  disable-model-invocation: true' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a key nested under another key was read as slash-only: $out"
grep -q 'lint: owned: agents/openai.yaml sets policy.allow_implicit_invocation: false but ' <<<"$out" ||
  fail "a key nested under another key was not reported as a disagreement: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
plain_skill

echo "lint-skills tests: passed"
