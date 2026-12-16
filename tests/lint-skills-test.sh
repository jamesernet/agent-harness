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

# 16. What counts is whether the sidecar turns implicit invocation off, not
#     whether the file exists. Codex reads the key under policy: only, so a
#     sidecar that sets it anywhere else, or to true, hides nothing: a skill
#     that is not slash-only passes with it, and a slash-only skill fails.
reset_bundles
mkdir -p "$fixture/skills/owned/agents"
printf '%s\n' 'interface:' '  display_name: Owned' 'allow_implicit_invocation: false' >"$fixture/skills/owned/agents/openai.yaml"
lint
[ "$rc" -eq 0 ] || fail "a sidecar with the key outside policy: failed a skill that is not slash-only: $out"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' 'disable-model-invocation: true' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill whose sidecar sets the key outside policy: passed lint: $out"
grep -q 'lint: owned: slash-only ' <<<"$out" || fail "the key outside policy: was not reported as no sidecar: $out"
printf '%s\n' 'policy:' '  allow_implicit_invocation: true' >"$fixture/skills/owned/agents/openai.yaml"
lint
[ "$rc" -ne 0 ] || fail "a slash-only skill whose sidecar leaves implicit invocation on passed lint: $out"
grep -q 'lint: owned: slash-only ' <<<"$out" || fail "the sidecar leaving implicit invocation on was not reported: $out"
rm -rf -- "${fixture:?}/skills/owned/agents"
printf '%s\n' '---' 'name: owned' 'description: An owned skill.' '---' '# Owned' >"$fixture/skills/owned/SKILL.md"

echo "lint-skills tests: passed"
