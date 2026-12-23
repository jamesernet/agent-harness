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
# No ceilings yet: the file must exist, as bundles.conf must.
printf '%s\n' '# no ceilings yet' >"$fixture/skills/word-ceilings.conf"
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
#     offers the skill to the model: a carriage return or a control byte
#     inside a comment is enough (the reviews of #350). So a sidecar that
#     mentions the key is accepted only when it is byte for byte the two
#     canonical lines. Every other file that mentions the key fails by name,
#     on a slash-only skill and on one that is not, whether Codex would
#     honour it or not.
reset_bundles
mkdir -p "$fixture/skills/owned/agents"
sidecar="$fixture/skills/owned/agents/openai.yaml"
plain_skill() {
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
}
slash_only_skill() {
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: true' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
}
# Each entry is the file's bytes, with printf %b escapes: \n ends a line, and
# \0NNN is the byte with that octal value. C is the canonical file.
C='policy:\n  allow_implicit_invocation: false\n'
refused_sidecars=(
  'interface:\n  display_name: Owned\nallow_implicit_invocation: false\n'
  'allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: true\n'
  'policy:\n  allow_implicit_invocation: "false"\n'
  'policy:\ninterface:\n  allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: false # why\n'
  'policy: # why\n  allow_implicit_invocation: false\n'
  '---\npolicy:\n  allow_implicit_invocation: false\n'
  'policy:\n    allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: False\n'
  'policy:\n  allow_implicit_invocation: FALSE\n'
  'policy: {allow_implicit_invocation: false}\n'
  'policy:\r\n  allow_implicit_invocation: false\r\n'
  'policy:\n\tallow_implicit_invocation: false\n'
  'policy:\n  other:\n    allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: false\npolicy:\n  allow_implicit_invocation: true\n'
  'policy:\n  allow_implicit_invocation: true\npolicy:\n  allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: false\n  allow_implicit_invocation: true\n'
  'policy:\n  allow_implicit_invocation: false#x\n'
  'policy:\n  allow_implicit_invocation : false\n'
  'policy:\n  Allow_Implicit_Invocation: false\n'
  "$C"'---\ninterface:\n  display_name: Owned\n'
  "$C"'interface:\n  display_name: "unclosed\n'
  "$C"'interface: 5\n'
  "$C"'interface:\n  short_description: Review: the queue\n'
  "$C"'interface:\n  display_name:\n    - a\n'
  "$C"'dependencies:\n  tools: nope\n'
  "$C"' interface:\n'
  "$C"'interface:\n  display_name: Owned\n'
  "$C"'\t\n'
  # The canonical lines with anything added, however harmless it looks.
  '# Slash-only: typed, never inferred.\n'"$C"
  "$C"'# a comment\n'
  'policy:\n  # the one key Codex reads here\n  allow_implicit_invocation: false\n'
  "$C"'\n'
  '\n'"$C"
  'policy: \n  allow_implicit_invocation: false\n'
  'policy:\n  allow_implicit_invocation: false  \n'
  'policy:\n  allow_implicit_invocation: false'
  '\0357\0273\0277'"$C"
  # A comment is not inert to Codex: it ends at a carriage return, at U+0085
  # and at U+2028, and a control byte or a byte that is not UTF-8 anywhere in
  # the file makes Codex drop the whole sidecar.
  '# c\rinterface: 5\n'"$C"
  "$C"'  # c\r  allow_implicit_invocation: true\n'
  '# c\0302\0205interface: 5\n'"$C"
  '# c\0342\0200\0250interface: 5\n'"$C"
  '# c\0001\n'"$C"
  '# c\0177\n'"$C"
  '# c\0014\n'"$C"
  "$C"'# c\0302\0200\n'
  '# c\0377\n'"$C"
  "$C"'\0377: [\n'
  "$C"'# c\0000\n'
  "$C"'\0000garbage: [\n'
  '# c\rpolicy:\n# d\r  allow_implicit_invocation: false\n'
)
for body in "${refused_sidecars[@]}"; do
  printf '%b' "$body" >"$sidecar"
  plain_skill
  lint
  [ "$rc" -ne 0 ] || fail "a sidecar the lint cannot vouch for passed on a skill that is not slash-only: $body"
  grep -q 'lint: owned: agents/openai.yaml mentions allow_implicit_invocation but is not byte for byte' <<<"$out" ||
    fail "the sidecar was not reported by name on a skill that is not slash-only: $body: $out"
  slash_only_skill
  lint
  [ "$rc" -ne 0 ] || fail "a sidecar the lint cannot vouch for passed on a slash-only skill: $body"
  grep -q 'lint: owned: agents/openai.yaml mentions allow_implicit_invocation but is not byte for byte' <<<"$out" ||
    fail "the sidecar was not reported by name on a slash-only skill: $body: $out"
  # One error, the true one: the lint does not know what Codex does with it.
  ! grep -q 'so Codex offers it to the model' <<<"$out" ||
    fail "a sidecar the lint cannot vouch for was also reported as offered by Codex: $body: $out"
done
# The canonical bytes are the one accepted file (cases 14 and 15 use them).
printf '%b' "$C" >"$sidecar"
slash_only_skill
lint
[ "$rc" -eq 0 ] || fail "the canonical sidecar did not pass on a slash-only skill: $out"
# A sidecar that does not mention the key hides nothing, whatever else it
# holds: a skill that is not slash-only passes with it, and a slash-only
# skill fails.
printf '%s\n' 'interface:' '  display_name: Owned' >"$sidecar"
plain_skill
lint
[ "$rc" -eq 0 ] || fail "a sidecar without the key failed a skill that is not slash-only: $out"
slash_only_skill
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill whose sidecar lacks the key passed lint: $out"
grep -q 'lint: owned: slash-only .*so Codex offers it to the model' <<<"$out" ||
  fail "a slash-only skill whose sidecar lacks the key was not reported: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
plain_skill

# 17. The frontmatter key is read the same way. Whether Claude Code takes
#     True, yes, a quoted value or a quoted key as slash-only is not something
#     the lint can know, so the frontmatter may mention the key on one line
#     only, and that line is exactly the key, a colon, a space and a bare true
#     or false. Every other mention fails by name, with or without a sidecar.
reset_bundles
refused_keys=(
  'disable-model-invocation: True'
  'disable-model-invocation: TRUE'
  'disable-model-invocation: yes'
  'disable-model-invocation: "true"'
  "disable-model-invocation: 'true'"
  'disable-model-invocation: trueish'
  'disable-model-invocation: true#x'
  'disable-model-invocation: true # typed, never inferred'
  'disable-model-invocation: true '
  'disable-model-invocation:  true'
  'disable-model-invocation:true'
  $'disable-model-invocation:\ttrue'
  'disable-model-invocation : true'
  'disable-model-invocation:'
  'disable-model-invocation: falsey'
  'disable-model-invocation: false#x'
  'disable-model-invocation: false # not slash-only'
  $'disable-model-invocation: false\ndisable-model-invocation: true'
  $'disable-model-invocation: true\ndisable-model-invocation: true'
  '"disable-model-invocation": true'
  "'disable-model-invocation': true"
  $'? disable-model-invocation\n: true'
  '!!str disable-model-invocation: true'
  '<<: {disable-model-invocation: true}'
  $'disable-model-invocation: false\n"disable-model-invocation": true'
  $'metadata:\n  disable-model-invocation: true'
  ' disable-model-invocation: true'
  $'disable-model-invocation: false\n# disable-model-invocation: true'
  $'disable-model-invocation: true\r'
  'Disable-Model-Invocation: true'
  $'disable-model-invocation: false\nDISABLE-MODEL-INVOCATION: true'
)
for key in "${refused_keys[@]}"; do
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' "$key" '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
  lint
  [ "$rc" -ne 0 ] || fail "a slash-only key the lint cannot vouch for passed with no sidecar: $key"
  grep -q 'lint: owned: the frontmatter may mention disable-model-invocation on one line only' <<<"$out" ||
    fail "the slash-only key was not reported by name: $key: $out"
  mkdir -p "$fixture/skills/owned/agents"
  printf '%b' "$C" >"$fixture/skills/owned/agents/openai.yaml"
  lint
  [ "$rc" -ne 0 ] || fail "a slash-only key the lint cannot vouch for passed with a sidecar: $key"
  grep -q 'lint: owned: the frontmatter may mention disable-model-invocation on one line only' <<<"$out" ||
    fail "the slash-only key was not reported by name beside a sidecar: $key: $out"
  rm -rf -- "${fixture:?}/skills/owned/agents"
done
# A bare false is the other accepted line: not slash-only, so no sidecar is
# owed, and one that hides the skill disagrees with it.
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: false' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -eq 0 ] || fail "a skill that says it is not slash-only failed lint: $out"
mkdir -p "$fixture/skills/owned/agents"
printf '%b' "$C" >"$fixture/skills/owned/agents/openai.yaml"
lint
[ "$rc" -ne 0 ] || fail "a sidecar hiding a skill that says it is not slash-only passed lint: $out"
grep -q 'lint: owned: agents/openai.yaml sets policy.allow_implicit_invocation: false but ' <<<"$out" ||
  fail "a sidecar hiding a skill that says it is not slash-only was not reported: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
# The key counts in the frontmatter and nowhere else. A body that holds the
# line, as a skill documenting the key would, is not slash-only and owes no
# sidecar (the full review of #350).
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' '' 'disable-model-invocation: true' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -eq 0 ] || fail "a body line holding the slash-only key was read as frontmatter: $out"
# Nor does it outvote a frontmatter that says false.
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: false' '---' '# Owned' '' 'disable-model-invocation: true' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -eq 0 ] || fail "a body line holding the slash-only key outvoted a frontmatter that says false: $out"
# And a body line that says false does not excuse a frontmatter spelling the
# lint refuses.
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: False' '---' '# Owned' '' 'disable-model-invocation: false' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a body line that says false excused a frontmatter spelling the lint refuses: $out"
grep -q 'lint: owned: the frontmatter may mention disable-model-invocation on one line only' <<<"$out" ||
  fail "the refused frontmatter spelling beside a body line was not reported by name: $out"
plain_skill

# Codex pins on an agent: codex-model is a non-empty single-line value and
# codex-effort is one of Codex's reasoning efforts. Claude-side keys are
# unaffected.
mkdir -p "$fixture/agents"
agent_file="$fixture/agents/pin.md"
write_agent() { printf '%s\n' '---' 'name: pin' 'description: A pinned agent.' 'model: haiku' "$@" '---' 'Body.' >"$agent_file"; }
write_agent 'codex-model: gpt-6-luna' 'codex-effort: xhigh'
lint
[ "$rc" -eq 0 ] || fail "a valid codex pin did not pass lint: $out"
for effort in low medium high xhigh max; do
  write_agent "codex-effort: $effort"
  lint
  [ "$rc" -eq 0 ] || fail "codex-effort $effort did not pass lint: $out"
done
for effort in minimal none ultra; do
  write_agent "codex-effort: $effort"
  lint
  [ "$rc" -ne 0 ] || fail "codex-effort $effort passed lint"
  grep -q "lint: agents/pin: codex-effort \"$effort\" is not low|medium|high|xhigh|max" <<<"$out" ||
    fail "bad codex-effort $effort not reported: $out"
done
# A codex-model with a quote, whitespace or a comment would be copied into
# the role's TOML as part of the name.
for value in '"gpt-6-luna"' "'gpt-6-luna'" 'gpt-6-luna # small' 'gpt-6-luna#x'; do
  write_agent "codex-model: $value"
  lint
  [ "$rc" -ne 0 ] || fail "codex-model $value passed lint"
  grep -qF "lint: agents/pin: codex-model \"$value\" contains whitespace, a quote or #" <<<"$out" ||
    fail "bad codex-model $value not reported by agent and key: $out"
done
write_agent 'codex-model: gpt-6-luna   '
lint
[ "$rc" -eq 0 ] || fail "trailing whitespace after codex-model failed lint: $out"
write_agent 'codex-model:'
lint
[ "$rc" -ne 0 ] || fail "an empty codex-model passed lint"
grep -q 'codex-model is empty' <<<"$out" || fail "empty codex-model not reported: $out"
write_agent 'codex-model: gpt-6-luna' 'codex-model: other'
lint
[ "$rc" -ne 0 ] || fail "a repeated codex-model passed lint"
rm -rf -- "${fixture:?}/agents"
# 18. A skill is installed as a copy of its own directory, beside the other
#     skills and nothing else from this repository. A relative link in
#     SKILL.md that climbs out of skills/ resolves in a checkout, where the
#     file it names exists as it does in this fixture, and names a file no
#     skills install carries. It fails, naming the skill and the link.
reset_bundles
mkdir -p "$fixture/agents"
printf '%s\n' '# Agents' >"$fixture/agents/README.md"
linking_skill() { # <the lines after the heading in SKILL.md>
  printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' "$@" >"$fixture/skills/owned/SKILL.md"
}
refused_link() { # <the link the lint names> <the lines in SKILL.md>
  local link="$1"
  shift
  linking_skill "$@"
  lint
  [ "$rc" -ne 0 ] || fail "a link that leaves skills/ passed lint: $*: $out"
  grep -qF "lint: owned: link $link resolves outside skills/ and vendor/" <<<"$out" ||
    fail "the link that leaves skills/ was not reported by skill and link: $*: $out"
}
refused_link '../../agents/README.md' 'Size the brief per [the agents README](../../agents/README.md).'
# An anchor, a query, a title, a space before the path or angle brackets
# around it do not hide it, and neither does a "." or an empty segment, which
# go nowhere. The link is named as written, with its anchor or query and
# without its title.
refused_link '../../agents/README.md#sizing-a-brief' 'See [sizing](../../agents/README.md#sizing-a-brief "Sizing a brief").'
refused_link '../../agents/README.md?plain=1' 'See [the raw file](../../agents/README.md?plain=1).'
refused_link '../../agents/README.md' 'See [the agents README]( ../../agents/README.md ).'
refused_link '../../agents/README.md' 'See [the agents README](<../../agents/README.md>).'
refused_link './/../../agents/README.md' 'See [the agents README](.//../../agents/README.md).'
# The repository root is outside, and so is a path that climbs past it and
# comes back in by the name of the checkout, which an install does not have.
refused_link '../..' 'See [the repository](../..).'
refused_link '../../../source/skills/owned/SKILL.md' 'See [this skill](../../../source/skills/owned/SKILL.md).'
# Every link on a line is read, not only the first, and a link written twice
# in one skill is reported once.
refused_link '../../agents/README.md' 'See [BRIEF](BRIEF.md) and then [the agents README](../../agents/README.md).'
linking_skill 'See [the agents README](../../agents/README.md).' 'Again, see [it](../../agents/README.md).'
lint
[ "$(grep -cF 'lint: owned: link ../../agents/README.md resolves outside' <<<"$out")" -eq 1 ] ||
  fail "a link that leaves skills/ twice was not reported once: $out"

# 19. What the check leaves alone. It reads the path as written and never the
#     disk, so a link that stays under skills/ passes whether or not its file
#     exists, and one into vendor/ passes. Only a relative path is resolved:
#     a URL, an absolute path and an anchor pass, whatever they contain.
allowed_link() { # <the lines in SKILL.md>
  linking_skill "$@"
  lint
  [ "$rc" -eq 0 ] || fail "a link that does not leave skills/ and vendor/ failed lint: $*: $out"
}
allowed_link 'See [BRIEF](BRIEF.md), [a file](./references/nope.md) and [the other skill](../owned/NOPE.md#top).'
allowed_link 'See [the vendored skill](../../vendor/vendored/SKILL.md) and [the skills directory](..).'
allowed_link 'See [the site](https://example.com/a/../../../../../b), [a path](/a/../../../../b) and [a step](#a/../../..).'
# A query and an anchor are not part of the path.
allowed_link 'See [a search](x.md?next=../../../../agents) and [a step](x.md#../../../../agents).'

# 20. Code is not set apart. Telling a code block or a code span from prose
#     means parsing Markdown, and each way of guessing it hid a link that a
#     renderer shows (the first review of #375): a span wrapped over two
#     lines, an odd or escaped backtick before the link, a fence line of one
#     kind inside a block of the other. So the same text fails wherever it
#     stands, and an example of such a link is written with a path that
#     stays inside.
refused_link '../../docs/adr/0001.md' 'Record the decision as:' '```md' '[ADR-001](../../docs/adr/0001.md)' '```'
refused_link '../../docs/adr/0002.md' 'or as:' '~~~' '[ADR-002](../../docs/adr/0002.md)' '~~~'
refused_link '../../docs/adr/0001.md' 'Write it as `[ADR-001](../../docs/adr/0001.md)`.'
refused_link '../../agents/README.md' 'Run `git status' '--short` and then see [the agents README](../../agents/README.md) or run `pwd`.'
refused_link '../../agents/README.md' 'Fences use ``` and see [the agents README](../../agents/README.md) or `code`.'
refused_link '../../agents/README.md' 'Wrap it in \` marks: [the agents README](../../agents/README.md) then \` again.'
refused_link '../../agents/README.md' '```' '~~~' '```' 'See [the agents README](../../agents/README.md).'
refused_link '../../agents/README.md' '~~~' '~~~ still code' '~~~' 'See [the agents README](../../agents/README.md).'
refused_link '../../agents/README.md' '````' '```' '````' 'See [the agents README](../../agents/README.md).'
# Nor is a line set apart by its indent, which a list item's text shares with
# an indented code block, or a span by the number of backticks around it.
refused_link '../../agents/README.md' '1. Step' '' '    See [the agents README](../../agents/README.md).'
refused_link '../../docs/adr/0001.md' 'Write it as ``[`0001`](../../docs/adr/0001.md)``.'
rm -rf -- "${fixture:?}/agents"
plain_skill

# 21. A skill directory holds one SKILL.md. Codex has listed a SKILL.md one
#     level below the top of a skill directory as a skill of its own (seen in
#     0.177.0), and no check here reads one, so a skill hidden at its top
#     level could still put a second skill in front of the model. An entry of
#     that name below the top fails, by skill and path; the same file under
#     another name passes (#362).
reset_bundles
nested_skill=('---' 'name: owned-extra' 'description: A nested skill.' '---' '# Nested')
# refused_nested <path below skills/owned>: a SKILL.md there fails by that path.
refused_nested() {
  mkdir -p "$fixture/skills/owned/$(dirname "$1")"
  printf '%s\n' "${nested_skill[@]}" >"$fixture/skills/owned/$1"
  lint
  [ "$rc" -ne 0 ] || fail "a SKILL.md at $1 inside a skill directory passed lint: $out"
  grep -Fq "lint: owned: $1 is a second SKILL.md" <<<"$out" ||
    fail "the SKILL.md at $1 was not reported by skill and path: $out"
  rm -rf -- "${fixture:?}/skills/owned/${1%%/*}"
}
# One level down, five levels down, in a hidden directory, and in a directory
# a repository usually ignores: the install copies all of them.
refused_nested 'extra/SKILL.md'
refused_nested 'a/b/c/d/e/SKILL.md'
refused_nested '.hidden/SKILL.md'
refused_nested 'node_modules/pkg/SKILL.md'
# Two at once are both reported.
mkdir -p "$fixture/skills/owned/extra" "$fixture/skills/owned/assets/deep"
printf '%s\n' "${nested_skill[@]}" >"$fixture/skills/owned/extra/SKILL.md"
printf '%s\n' "${nested_skill[@]}" >"$fixture/skills/owned/assets/deep/SKILL.md"
lint
for nested in extra/SKILL.md assets/deep/SKILL.md; do
  grep -Fq "lint: owned: $nested is a second SKILL.md" <<<"$out" ||
    fail "one of two nested SKILL.md files was not reported: $nested: $out"
done
rm -rf -- "${fixture:?}/skills/owned/extra"
# The same file under another name passes.
mv "$fixture/skills/owned/assets/deep/SKILL.md" "$fixture/skills/owned/assets/deep/SKILL.md.tmpl"
lint
[ "$rc" -eq 0 ] || fail "a skill template under another name failed lint: $out"
rm -rf -- "${fixture:?}/skills/owned/assets"
# The entry is found by its name, whatever it is: a symlink is copied too.
mkdir -p "$fixture/skills/owned/extra"
ln -s ../SKILL.md "$fixture/skills/owned/extra/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a symlink named SKILL.md inside a skill directory passed lint: $out"
grep -Fq 'lint: owned: extra/SKILL.md is a second SKILL.md' <<<"$out" ||
  fail "the symlink named SKILL.md was not reported by skill and path: $out"
rm -rf -- "${fixture:?}/skills/owned/extra"
# So is a directory of that name: the search does not ask what the entry is
# (the narrow re-review of #403).
mkdir -p "$fixture/skills/owned/extra/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a directory named SKILL.md inside a skill directory passed lint: $out"
grep -Fq 'lint: owned: extra/SKILL.md is a second SKILL.md' <<<"$out" ||
  fail "the directory named SKILL.md was not reported by skill and path: $out"
rm -rf -- "${fixture:?}/skills/owned/extra"
# A skill directory that is itself a symlink is searched through the link:
# the install copies what it points at (the first review of the fix for #362).
mkdir -p "$tmp/elsewhere/linked/extra"
printf '%s\n' '---' 'name: linked' 'description: A linked skill.' '---' '# Linked' >"$tmp/elsewhere/linked/SKILL.md"
printf '%s\n' "${nested_skill[@]}" >"$tmp/elsewhere/linked/extra/SKILL.md"
ln -s "$tmp/elsewhere/linked" "$fixture/skills/linked"
printf '%s\n' 'core|linked' >>"$bundles"
lint
[ "$rc" -ne 0 ] || fail "a SKILL.md nested in a symlinked skill directory passed lint: $out"
grep -Fq 'lint: linked: extra/SKILL.md is a second SKILL.md' <<<"$out" ||
  fail "the SKILL.md nested in a symlinked skill directory was not reported: $out"
rm -- "$fixture/skills/linked"
reset_bundles
# A symlinked directory below the top is not followed, as the check says: the
# install copies the link, not what it points at.
mkdir -p "$tmp/elsewhere/held"
printf '%s\n' "${nested_skill[@]}" >"$tmp/elsewhere/held/SKILL.md"
ln -s "$tmp/elsewhere/held" "$fixture/skills/owned/ref"
lint
[ "$rc" -eq 0 ] || fail "a SKILL.md behind a symlinked subdirectory was reported, which the check does not follow: $out"
rm -- "$fixture/skills/owned/ref"
# A directory the lint cannot read is not a directory with nothing in it. Root
# reads it anyway, so the fixture means nothing there.
if [ "$(id -u)" -ne 0 ]; then
  mkdir -p "$fixture/skills/owned/locked"
  printf '%s\n' "${nested_skill[@]}" >"$fixture/skills/owned/locked/SKILL.md"
  chmod 000 "$fixture/skills/owned/locked"
  lint
  chmod 755 "$fixture/skills/owned/locked"
  [ "$rc" -ne 0 ] || fail "a skill directory the lint could not search passed lint: $out"
  grep -Fq 'lint: owned: could not be searched for a second SKILL.md' <<<"$out" ||
    fail "the unreadable directory was not reported by skill: $out"
  # What the search did find is still reported beside the failure.
  mkdir -p "$fixture/skills/owned/extra"
  printf '%s\n' "${nested_skill[@]}" >"$fixture/skills/owned/extra/SKILL.md"
  chmod 000 "$fixture/skills/owned/locked"
  lint
  chmod 755 "$fixture/skills/owned/locked"
  for line in 'could not be searched for a second SKILL.md' 'extra/SKILL.md is a second SKILL.md'; do
    grep -Fq "lint: owned: $line" <<<"$out" ||
      fail "a failed search and a nested SKILL.md it did find were not both reported: $line: $out"
  done
  rm -rf -- "${fixture:?}/skills/owned/locked" "${fixture:?}/skills/owned/extra"
fi
lint
[ "$rc" -eq 0 ] || fail "the fixture tree did not pass lint after the nested cases: $out"

# 22. A flat install target cannot hold two skills of one name, so a name an
#     owned and a vendored skill share fails. The names are listed the way the
#     installer lists them, from the directory globs, which follow a symlink:
#     a skill directory that is itself a symlink counts, under either root.
#     The installer refuses such a tree, and the lint is where it is meant to
#     be caught first (#412).
reset_bundles
second_vendored=('---' 'name: vendored' 'description: An owned skill with a vendored name.' '---' '# Vendored')
# refused_duplicate <name> <what the tree holds>: the lint fails, naming <name>.
refused_duplicate() {
  lint
  [ "$rc" -ne 0 ] || fail "$2 passed lint: $out"
  grep -Fxq "lint: $1: duplicate skill name" <<<"$out" ||
    fail "$2 was not reported as a duplicate skill name: $out"
}
# A third skill sorts between the two in the order the globs list them, so
# the pair is found only if the names are sorted first.
mkdir -p "$fixture/skills/vendored" "$fixture/vendor/another"
printf '%s\n' "${second_vendored[@]}" >"$fixture/skills/vendored/SKILL.md"
printf '%s\n' '# Another vendored skill' >"$fixture/vendor/another/SKILL.md"
refused_duplicate vendored "an owned and a vendored skill of one name"
rm -rf -- "${fixture:?}/skills/vendored" "${fixture:?}/vendor/another"
# Only a directory whose SKILL.md is a file is a skill, here as in the
# installer: a leftover directory with a vendored skill's name is not a second
# skill of that name, whatever else the lint says about it.
mkdir -p "$fixture/skills/vendored/SKILL.md"
lint
if grep -Fq 'duplicate skill name' <<<"$out"; then
  fail "a directory whose SKILL.md is not a file was counted as a skill of that name: $out"
fi
rm -rf -- "${fixture:?}/skills/vendored"
# The owned one is a symlink to a directory kept outside the tree.
mkdir -p "$tmp/elsewhere/vendored"
printf '%s\n' "${second_vendored[@]}" >"$tmp/elsewhere/vendored/SKILL.md"
ln -s "$tmp/elsewhere/vendored" "$fixture/skills/vendored"
refused_duplicate vendored "a symlinked owned skill directory with a vendored skill's name"
rm -- "$fixture/skills/vendored"
# The vendored one is the symlink.
mkdir -p "$tmp/elsewhere/owned"
printf '%s\n' '# Vendored skill' >"$tmp/elsewhere/owned/SKILL.md"
ln -s "$tmp/elsewhere/owned" "$fixture/vendor/owned"
refused_duplicate owned "a symlinked vendored skill directory with an owned skill's name"
rm -- "$fixture/vendor/owned"
# Two names that differ only in case are one name where the install target's
# filesystem ignores case, as the macOS default does, so they are refused too,
# with every spelling named. The pair sits under different roots here, where
# such a filesystem can hold both (#498).
mkdir -p "$fixture/vendor/Owned"
printf '%s\n' '# Vendored skill' >"$fixture/vendor/Owned/SKILL.md"
refused_duplicate "Owned, owned" "an owned and a vendored skill whose names differ only in case"
rm -rf -- "${fixture:?}/vendor/Owned"
# Within one root the pair needs a filesystem that tells the two names apart.
if [ ! -e "$fixture/vendor/Vendored" ]; then
  mkdir -p "$fixture/vendor/Vendored"
  printf '%s\n' '# Vendored skill' >"$fixture/vendor/Vendored/SKILL.md"
  refused_duplicate "Vendored, vendored" "two vendored skills whose names differ only in case"
  rm -rf -- "${fixture:?}/vendor/Vendored"
fi
lint
[ "$rc" -eq 0 ] || fail "the fixture tree did not pass lint after the duplicate-name cases: $out"

# 23. A skill with a recorded word ceiling (skills/word-ceilings.conf, one
#     `skill|ceiling|reason` line each) fails once its SKILL.md has more words
#     than that, naming the skill, its count and its ceiling; at the ceiling it
#     passes. The whole file is counted, frontmatter included. A missing file
#     and a line that is not skill|digits|reason fail too: the check does not
#     fail open.
reset_bundles
ceilings="$fixture/skills/word-ceilings.conf"
words="$(wc -w <"$fixture/skills/owned/SKILL.md" | tr -d ' ')"
printf '%s\n' '# comment line' "owned|$words|the count when the ceiling was set" >"$ceilings"
lint
[ "$rc" -eq 0 ] || fail "a SKILL.md at its word ceiling did not pass lint: $out"
printf '%s\n' 'more' >>"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a SKILL.md one word over its ceiling passed lint: $out"
grep -Fq "owned: SKILL.md has $((words + 1)) words, over its ceiling of $words" <<<"$out" ||
  fail "the over-ceiling skill was not reported with its count and ceiling: $out"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
printf '%s\n' 'owned|one more' >"$ceilings"
lint
[ "$rc" -ne 0 ] || fail "a ceiling that is not a number passed lint: $out"
grep -Fq 'skills/word-ceilings.conf:1' <<<"$out" || fail "the bad ceiling line was not reported: $out"
printf '%s\n' "owned|$words|" >"$ceilings"
lint
[ "$rc" -ne 0 ] || fail "a ceiling with no reason passed lint: $out"
printf '%s\n' "ghost|10|a skill that is gone" >"$ceilings"
lint
[ "$rc" -ne 0 ] || fail "a ceiling for a missing skill passed lint: $out"
grep -Fq 'ghost' <<<"$out" || fail "the missing skill's ceiling was not reported: $out"
for bad in 'owned: 5, raised for a reason' 'owned|5' 'owned||reason' '|5|reason' 'owned|5|   ' 'owned|5x|reason'; do
  printf '%s\n' "$bad" >"$ceilings"
  lint
  [ "$rc" -ne 0 ] || fail "the ceiling line \"$bad\" passed lint: $out"
  grep -Fq 'skills/word-ceilings.conf:1' <<<"$out" || fail "the ceiling line \"$bad\" was not reported by line: $out"
done
rm -f "$ceilings"
lint
[ "$rc" -ne 0 ] || fail "a missing skills/word-ceilings.conf passed lint: $out"
grep -Fq 'skills/word-ceilings.conf: missing' <<<"$out" || fail "the missing ceilings file was not reported: $out"
printf '%s\n' '# no ceilings yet' >"$ceilings"
lint
[ "$rc" -eq 0 ] || fail "a ceilings file with only a comment failed lint: $out"

# 24. Every owned JSON document parses, and a skill directory that is a
#     symlink is read through the link, because the installer copies through
#     it. Vendored content stays outside the check (#498).
reset_bundles
printf '%s\n' 'core|linked' >>"$bundles"
linked=('---' 'name: linked' 'description: A skill with a JSON document.' '---' '# Linked')
# refused_json <what the tree holds>: the lint fails, naming the document
# once, by its path under skills/.
refused_json() {
  lint
  [ "$rc" -ne 0 ] || fail "$1 passed lint: $out"
  [ "$(grep -Fxc 'lint: skills/linked/evals/evals.json: invalid JSON' <<<"$out")" -eq 1 ] ||
    fail "$1 was not reported once as invalid JSON by its path: $out"
}
mkdir -p "$fixture/skills/linked/evals"
printf '%s\n' "${linked[@]}" >"$fixture/skills/linked/SKILL.md"
printf '%s\n' '{broken' >"$fixture/skills/linked/evals/evals.json"
refused_json "an invalid JSON document in a skill directory"
# The same directory, kept outside the tree and reached through a symlink.
mkdir -p "$tmp/outside"
mv "$fixture/skills/linked" "$tmp/outside/linked"
ln -s "$tmp/outside/linked" "$fixture/skills/linked"
refused_json "an invalid JSON document in a symlinked skill directory"
# Every symlinked skill directory is searched, not one of them, and a document
# is reported once.
mkdir -p "$tmp/outside/also"
printf '%s\n' '---' 'name: also' 'description: A second linked skill.' '---' '# Also' >"$tmp/outside/also/SKILL.md"
printf '%s\n' '{broken' >"$tmp/outside/also/also.json"
ln -s "$tmp/outside/also" "$fixture/skills/also"
printf '%s\n' 'core|also' >>"$bundles"
lint
for document in skills/also/also.json skills/linked/evals/evals.json; do
  [ "$(grep -Fxc "lint: $document: invalid JSON" <<<"$out")" -eq 1 ] ||
    fail "two symlinked skill directories did not each have their invalid JSON document reported once: $document: $out"
done
rm -- "$fixture/skills/also"
reset_bundles
printf '%s\n' 'core|linked' >>"$bundles"
# A directory find cannot read elsewhere in the tree does not cost the search
# behind the link. Root reads it anyway, so the fixture means nothing there.
if [ "$(id -u)" -ne 0 ]; then
  mkdir -p "$fixture/locked"
  chmod 000 "$fixture/locked"
  lint
  chmod 755 "$fixture/locked"
  rmdir "$fixture/locked"
  [ "$rc" -ne 0 ] && grep -Fxq 'lint: skills/linked/evals/evals.json: invalid JSON' <<<"$out" ||
    fail "an unreadable directory in the tree hid an invalid JSON document in a symlinked skill directory: $out"
fi
# A document that parses is not reported, through the link or otherwise.
printf '%s\n' '{"evals": []}' >"$tmp/outside/linked/evals/evals.json"
lint
[ "$rc" -eq 0 ] || fail "a valid JSON document in a symlinked skill directory failed lint: $out"
rm -- "$fixture/skills/linked"
reset_bundles
# Vendored JSON is upstream's: not read in a directory, nor through a symlink.
printf '%s\n' '{broken' >"$fixture/vendor/vendored/broken.json"
printf '%s\n' '{broken' >"$tmp/elsewhere/owned/broken.json"
ln -s "$tmp/elsewhere/owned" "$fixture/vendor/linked"
lint
[ "$rc" -eq 0 ] || fail "an invalid JSON document under vendor/ failed lint: $out"
rm -- "$fixture/vendor/vendored/broken.json" "$fixture/vendor/linked"

echo "lint-skills tests: passed"
