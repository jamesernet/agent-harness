#!/usr/bin/env bash
set -euo pipefail

# The marker is rewritten, not preserved.
#
# sync_block used to reprint whatever llmctx:begin line the destination already
# had, so the marker was write-once: the only path that ever wrote it was the
# one that created the file. A repository rename could therefore never reach an
# existing mirror, and check-lib-sync.sh compares block CONTENT only, so the
# stale marker would never fail anything either. It would just rot.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# A direct test run may inherit hook-local Git variables; fixture Git must not.
while IFS= read -r variable; do
  unset "$variable"
done < <(git rev-parse --local-env-vars)

# The map's consumer roots are under HOME. Point HOME at a temp directory
# before the script is even sourced, so no path in this file, and no sourcing
# guard that fails to stop a run, can reach a real website checkout.
export HOME="$tmp/test-home"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export XDG_CONFIG_HOME="$HOME/xdg-config" XDG_CACHE_HOME="$HOME/xdg-cache"
export XDG_DATA_HOME="$HOME/xdg-data" XDG_STATE_HOME="$HOME/xdg-state"
helper_rel=bin/lib/publish.sh
# shellcheck source=/dev/null
source "$SCRIPT_DIR/../$helper_rel"

fail() {
  echo "publish-sync tests: FAILED — $1" >&2
  exit 1
}

# A fresh consumer has no implicit publication destinations.
status=0
out="$("$BASH" "$SCRIPT_DIR/../bin/publish-sync.sh" --check 2>&1)" || status=$?
[[ "$status" == 0 && "$out" == 'no publication destinations configured; nothing to sync or check.' ]] ||
  fail "an unconfigured publisher did not report its empty state (exit $status): $out"

# The consumer owns its map. These invented entries also exercise the
# former default map's linked-rule pairs through explicit configuration.
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
SYNC_MAP=(
  "rules/behavioral-guidelines.md|$HOME/sites/demo.example|lib/behavioral.md"
  "rules/subagent-models.md|$HOME/sites/demo.example|lib/subagent-models.md"
  "rules/handoff-and-briefs.md|$HOME/sites/demo.example|lib/handoff.md"
  "rules/session-messages.md|$HOME/sites/demo.example|lib/session-messages.md"
  "brand/voice-and-style.md|$HOME/sites/other.example|lib/voice.md"
)
for entry in "${SYNC_MAP[@]}"; do
  IFS='|' read -r source_rel repo_root target_rel <<<"$entry"
  git config --global --add llmctx.publish "$source_rel|~/${repo_root#"$HOME/"}|$target_rel"
done

src="$tmp/source.md"
printf 'new body line one\nnew body line two\n' >"$src"

# 1. A destination carrying a STALE marker gets the current one.
dest="$tmp/stale.md"
cat >"$dest" <<'EOF'
---
title: keep me
---
<!-- llmctx:begin — synced from llm-context/brand/voice-and-style.md; edit there, then run bin/build-adapters.sh. Do not edit between these markers. -->
old body
<!-- llmctx:end -->
trailing line
EOF

sync_block "brand/voice-and-style.md" "$src" "$dest"

grep -q 'synced from agent-harness/brand/voice-and-style.md' "$dest" ||
  fail "stale marker was preserved instead of rewritten"
grep -q 'llm-context' "$dest" &&
  fail "old repository name survived the sync"
grep -q 'title: keep me' "$dest" || fail "frontmatter above the marker was lost"
grep -q 'trailing line' "$dest" || fail "content below the marker was lost"
grep -q 'new body line two' "$dest" || fail "body was not replaced"
grep -q 'old body' "$dest" && fail "old body survived"
[[ "$(grep -c 'llmctx:begin' "$dest")" == "1" ]] || fail "marker duplicated"
# The marker names the command through the dispatcher, which outlives a rename
# of the script behind it.
grep -q 'then run bin/llmctx publish sync\.' "$dest" ||
  fail "the marker does not name the dispatcher command"

# 2. A destination with NO marker gets the same marker text. One definition,
#    both paths — the asymmetry is what allowed the bug.
fresh="$tmp/fresh.md"
: >"$fresh"
sync_block "rules/handoff-and-briefs.md" "$src" "$fresh"
grep -q 'synced from agent-harness/rules/handoff-and-briefs.md' "$fresh" ||
  fail "creation path wrote a different marker"

# 3. Re-running is a no-op.
before="$(cat "$dest")"
sync_block "brand/voice-and-style.md" "$src" "$dest"
[[ "$before" == "$(cat "$dest")" ]] || fail "sync is not idempotent"

# 4. The command line, run as a subprocess against fixtures only (#243).
#
# A fixture harness repository holds a copy of the script and every source the
# map names, so --ref has commits to read and this checkout is never edited.
# HOME is a temp directory on every call, and the map's consumer roots live
# under HOME, so even a run whose flags were ignored could not reach a real
# website checkout.
fixture_git() {
  git -c user.name=fixture -c user.email=fixture@example.invalid \
    -c core.hooksPath=/dev/null -c commit.gpgsign=false -c tag.gpgsign=false "$@"
}

consumer_of() {
  local root
  IFS='|' read -r _ root _ <<<"$1"
  basename "$root"
}

fixture_home="$tmp/home"
fixture_tmp="$tmp/tmpdir"
mkdir -p "$fixture_home" "$fixture_tmp"
harness="$tmp/harness"
git init -q "$harness"
mkdir -p "$harness/bin/lib"
cp "$SCRIPT_DIR/../bin/publish-sync.sh" "$harness/bin/"
cp "$SCRIPT_DIR/../bin/lib/publish.sh" "$harness/bin/lib/"
fixture_git -C "$harness" add bin
fixture_git -C "$harness" commit -q -m "script only"
for entry in "${SYNC_MAP[@]}"; do
  source_rel="${entry%%|*}"
  mkdir -p "$harness/$(dirname "$source_rel")"
  printf 'committed %s\n' "$source_rel" >"$harness/$source_rel"
done
fixture_git -C "$harness" add -A
fixture_git -C "$harness" commit -q -m "sources"

consumer="$(consumer_of "${SYNC_MAP[0]}")"
consumer_targets=()
for entry in "${SYNC_MAP[@]}"; do
  if [[ "$(consumer_of "$entry")" == "$consumer" ]]; then
    consumer_targets+=("${entry##*|}")
  fi
done

run_sync() {
  HOME="$fixture_home" TMPDIR="$fixture_tmp" "$BASH" "$harness/bin/publish-sync.sh" "$@"
}

new_site() {
  git init -q "$tmp/$1"
  printf '%s\n' "$tmp/$1"
}

# 4a. --consumer and --root sync that consumer's entries into the given root.
site="$(new_site site-worktree)"
# Author voice is owned by the website, even when its other context is synced.
owned_voice="$tmp/owned-voice.md"
printf 'Website-owned personal voice; preserve byte for byte.\n' >"$owned_voice"
for owned_target in lib/voice-and-style.md docs/knowledge/principles/voice-and-style.md; do
  mkdir -p "$site/$(dirname "$owned_target")"
  cp "$owned_voice" "$site/$owned_target"
done
status=0
out="$(run_sync --consumer "$consumer" --root "$site" 2>&1)" || status=$?
[[ "$status" == 0 ]] || fail "sync into --root exited $status: $out"
[[ "$(grep -c '^synced: ' <<<"$out")" == "${#consumer_targets[@]}" ]] ||
  fail "sync into --root did not sync exactly the consumer's entries: $out"
for target_rel in "${consumer_targets[@]}"; do
  grep -q '^committed ' "$site/$target_rel" ||
    fail "sync into --root did not write $target_rel"
done
[[ -z "$(find "$fixture_home" -mindepth 1)" ]] ||
  fail "sync into --root wrote under HOME, the default consumer roots"
for owned_target in lib/voice-and-style.md docs/knowledge/principles/voice-and-style.md; do
  cmp "$owned_voice" "$site/$owned_target" >/dev/null ||
    fail "sync overwrote the website-owned voice guide: $owned_target"
done

# 4b. --check against the same root is clean, then reports drift.
status=0
out="$(run_sync --check --consumer "$consumer" --root "$site" 2>&1)" || status=$?
[[ "$status" == 0 ]] || fail "--check against a synced --root exited $status: $out"
awk '/llmctx:end/{print "hand edit inside"} {print}' "$site/${consumer_targets[0]}" >"$tmp/edited"
mv "$tmp/edited" "$site/${consumer_targets[0]}"
status=0
out="$(run_sync --check --consumer "$consumer" --root "$site" 2>&1)" || status=$?
[[ "$status" == 1 ]] || fail "--check against a drifted --root exited $status: $out"
grep -qF "drift: $site/${consumer_targets[0]}" <<<"$out" ||
  fail "--check did not name the drifted file under --root: $out"

# 4c. Usage errors exit 2 and write nothing.
expect_usage_error() {
  local what="$1" status=0 out
  shift
  out="$(run_sync "$@" 2>&1)" || status=$?
  [[ "$status" == 2 ]] || fail "$what exited $status, not 2: $out"
  printf '%s\n' "$out"
}
expect_usage_error "--root without --consumer" --root "$site" >/dev/null
out="$(expect_usage_error "an unknown consumer" --consumer no-such-site --root "$site")"
grep -qF "$consumer" <<<"$out" || fail "an unknown consumer did not list the known names: $out"
mkdir -p "$tmp/not-a-repo"
expect_usage_error "a --root that is not a git work tree" \
  --consumer "$consumer" --root "$tmp/not-a-repo" >/dev/null
expect_usage_error "an unknown flag" --frobnicate >/dev/null
expect_usage_error "--consumer without a value" --consumer >/dev/null
[[ -z "$(find "$fixture_home" "$tmp/not-a-repo" -mindepth 1)" ]] ||
  fail "a usage error wrote files"

# 4d. With no --consumer, every entry is still visited: under the temp HOME no
#     consumer is cloned, so --check names each one as missing. --consumer
#     alone keeps the map's roots and narrows the run to that consumer.
status=0
out="$(run_sync --check 2>&1)" || status=$?
[[ "$status" == 1 ]] || fail "--check with no consumers cloned exited $status: $out"
[[ "$(grep -c '^missing consumer repo: ' <<<"$out")" == "${#SYNC_MAP[@]}" ]] ||
  fail "--check without --consumer did not visit every map entry: $out"
status=0
out="$(run_sync --check --consumer "$consumer" 2>&1)" || status=$?
[[ "$status" == 1 ]] || fail "--check --consumer with nothing cloned exited $status: $out"
[[ "$(grep -c "^missing consumer repo: $fixture_home/.*/$consumer\$" <<<"$out")" == "$(grep -c '^missing consumer repo: ' <<<"$out")" ]] ||
  fail "--consumer visited another consumer's entries: $out"
[[ "$(grep -c '^missing consumer repo: ' <<<"$out")" == "${#consumer_targets[@]}" ]] ||
  fail "--consumer did not visit each of its entries: $out"

# 4e. --ref HEAD writes what a plain sync writes while the tree is clean.
plain="$(new_site site-plain)"
at_head="$(new_site site-at-head)"
run_sync --consumer "$consumer" --root "$plain" >/dev/null || fail "plain sync failed"
run_sync --ref HEAD --consumer "$consumer" --root "$at_head" >/dev/null ||
  fail "--ref HEAD failed"
diff -r -x .git "$plain" "$at_head" >/dev/null ||
  fail "--ref HEAD wrote something other than a plain sync"

# Executable files are regular sources too, including at a pinned ref.
printf '#!/usr/bin/env bash\nprintf "public fixture\\n"\n' >"$harness/executable-source.sh"
chmod +x "$harness/executable-source.sh"
fixture_git -C "$harness" add executable-source.sh
fixture_git -C "$harness" commit -q -m "executable source"
executable_config="$tmp/executable.gitconfig"
git config --file "$executable_config" --add llmctx.publish \
  "executable-source.sh|$tmp/executable.example|lib/source.sh"
executable_plain="$(new_site executable-plain)"
executable_ref="$(new_site executable-ref)"
out="$(GIT_CONFIG_GLOBAL="$executable_config" run_sync --consumer executable.example --root "$executable_plain")" ||
  fail "an executable source did not sync from the working tree: $out"
status=0
out="$(GIT_CONFIG_GLOBAL="$executable_config" run_sync --consumer executable.example --root "$executable_ref" --ref HEAD 2>&1)" || status=$?
[[ "$status" == 0 ]] ||
  fail "an executable source did not sync from --ref (exit $status): $out"
cmp "$executable_plain/lib/source.sh" "$executable_ref/lib/source.sh" >/dev/null ||
  fail "an executable source differed between plain sync and --ref"
out="$(GIT_CONFIG_GLOBAL="$executable_config" run_sync --check --consumer executable.example --root "$executable_ref" --ref HEAD)" ||
  fail "--check rejected the synced executable source: $out"

# 4f. --ref reads the committed source, not an uncommitted edit, and --check
#     compares against the same ref.
#     The consumer and its first target both come from the map's first entry.
edited_source="${SYNC_MAP[0]%%|*}"
printf 'uncommitted edit\n' >"$harness/$edited_source"
from_ref="$(new_site site-from-ref)"
run_sync --consumer "$consumer" --root "$from_ref" --ref HEAD >/dev/null ||
  fail "--ref HEAD failed with an uncommitted edit in the tree"
grep -q "committed $edited_source" "$from_ref/${consumer_targets[0]}" ||
  fail "--ref HEAD did not write the committed source"
grep -q 'uncommitted edit' "$from_ref/${consumer_targets[0]}" &&
  fail "--ref HEAD wrote the uncommitted working-tree edit"
run_sync --check --ref HEAD --consumer "$consumer" --root "$from_ref" >/dev/null ||
  fail "--check --ref HEAD reported drift against a sync from HEAD"
status=0
out="$(run_sync --check --consumer "$consumer" --root "$from_ref" 2>&1)" || status=$?
[[ "$status" == 1 ]] ||
  fail "--check without --ref did not see the working-tree edit: $out"
fixture_git -C "$harness" checkout -q -- "$edited_source"

# 4g. A ref that does not resolve is a usage error. At a ref that does, one
#     source that is missing, or is not a regular file, fails the whole run
#     before anything is written: a partial sync would leave the root matching
#     no release.
expect_usage_error "a ref that does not resolve" \
  --ref no-such-ref --consumer "$consumer" --root "$from_ref" >/dev/null

other_source=""
for entry in "${SYNC_MAP[@]}"; do
  if [[ "$(consumer_of "$entry")" == "$consumer" && "${entry%%|*}" != "$edited_source" ]]; then
    other_source="${entry%%|*}"
  fi
done
[[ -n "$other_source" ]] || fail "the fixture needs a consumer with two sources"

fixture_branch="$(fixture_git -C "$harness" symbolic-ref --short HEAD)"
fixture_git -C "$harness" checkout -q --detach
fixture_git -C "$harness" rm -q "$edited_source"
fixture_git -C "$harness" commit -q -m "one source missing"
fixture_git -C "$harness" tag one-missing
fixture_git -C "$harness" checkout -q --detach "$fixture_branch"
rm "$harness/$edited_source"
ln -s "a-link-target" "$harness/$edited_source"
fixture_git -C "$harness" add "$edited_source"
fixture_git -C "$harness" commit -q -m "one source is a symlink"
fixture_git -C "$harness" tag symlink-source
fixture_git -C "$harness" checkout -q "$fixture_branch"

expect_nothing_written() {
  local what="$1" ref="$2" site status=0 out
  site="$(new_site "site-$ref")"
  out="$(run_sync --ref "$ref" --consumer "$consumer" --root "$site" 2>&1)" || status=$?
  [[ "$status" == 1 ]] || fail "$what exited $status, not 1: $out"
  printf '%s\n' "$out"
  [[ -z "$(find "$site" -mindepth 1 -not -path "$site/.git*")" ]] ||
    fail "$what still wrote into the root: $(find "$site" -mindepth 1 -not -path "$site/.git*")"
}
out="$(expect_nothing_written "one source missing at --ref" one-missing)"
grep -qF "missing source at one-missing: $edited_source" <<<"$out" ||
  fail "a source missing at --ref was not named: $out"
grep -qF "$other_source" <<<"$out" &&
  fail "a source present at --ref was reported: $out"
out="$(expect_nothing_written "a symlink source at --ref" symlink-source)"
grep -qF "not a regular file at symlink-source: $edited_source" <<<"$out" ||
  fail "a symlink source at --ref was not named: $out"

# 4h. --ref leaves no temporary files behind, in TMPDIR or in the root.
[[ -z "$(find "$fixture_tmp" -mindepth 1)" ]] ||
  fail "--ref left temporary files in TMPDIR: $(find "$fixture_tmp" -mindepth 1)"
[[ -z "$(find "$tmp"/site-* -name '.llmctx-publish.*')" ]] ||
  fail "a sync left a temporary file in a consumer root"

# Loading the supported helper entry point must never start publication, even
# when the caller gives it the same $0. All mapped roots are redirected under
# the disposable HOME before the import, and retain their exact contents.
printf '%s\n' 'keep consumer contents' >"$tmp/import-expected"
for entry in "${SYNC_MAP[@]}"; do
  IFS='|' read -r _ repo_root target_rel <<<"$entry"
  [[ "$repo_root" == "$HOME/"* ]] || fail "a fixture consumer is not under HOME"
  redirected="$fixture_home/${repo_root#"$HOME/"}"
  [[ -d "$redirected/.git" ]] || fixture_git init -q "$redirected"
  mkdir -p "$(dirname "$redirected/$target_rel")"
  cp "$tmp/import-expected" "$redirected/$target_rel"
done
status=0
out="$(HOME="$fixture_home" TMPDIR="$fixture_tmp" \
  XDG_CONFIG_HOME="$fixture_home/xdg-config" XDG_CACHE_HOME="$fixture_home/xdg-cache" \
  XDG_DATA_HOME="$fixture_home/xdg-data" XDG_STATE_HOME="$fixture_home/xdg-state" \
  "$BASH" -c 'source "$0"' "$harness/$helper_rel" 2>&1)" || status=$?
[[ "$status" == 0 ]] || fail "helper import failed: $out"
[[ -z "$out" ]] || fail "helper import ran publication: $out"
for entry in "${SYNC_MAP[@]}"; do
  IFS='|' read -r _ repo_root target_rel <<<"$entry"
  redirected="$fixture_home/${repo_root#"$HOME/"}"
  cmp -s "$tmp/import-expected" "$redirected/$target_rel" ||
    fail "helper import changed a consumer file"
done

# 5. The synced handoff rule sends its reader to the session messages rule, so
# the consumer that carries the one carries the other (#503).
handoff_consumer=""
messages_consumer=""
for entry in "${SYNC_MAP[@]}"; do
  case "${entry%%|*}" in
    rules/handoff-and-briefs.md) handoff_consumer="$(consumer_of "$entry")" ;;
    rules/session-messages.md) messages_consumer="$(consumer_of "$entry")" ;;
  esac
done
[[ -n "$handoff_consumer" && "$messages_consumer" == "$handoff_consumer" ]] ||
  fail "the handoff rule is synced to ${handoff_consumer:-no consumer}, but the session messages rule it points to is synced to ${messages_consumer:-no consumer}"

# 6. The synced behavioral rule sends a delegating reader to the subagent model
# rule, which moved out of it in #524, so the consumer that carries the one
# carries the other (#582).
behavioral_consumer=""
models_consumer=""
for entry in "${SYNC_MAP[@]}"; do
  case "${entry%%|*}" in
    rules/behavioral-guidelines.md) behavioral_consumer="$(consumer_of "$entry")" ;;
    rules/subagent-models.md) models_consumer="$(consumer_of "$entry")" ;;
  esac
done
[[ -n "$behavioral_consumer" && "$models_consumer" == "$behavioral_consumer" ]] ||
  fail "the behavioral rule is synced to ${behavioral_consumer:-no consumer}, but the subagent model rule it points to is synced to ${models_consumer:-no consumer}"

# Validate the complete private map before the first destination write.
preflight_site="$(new_site map-preflight)"
preflight_config="$tmp/preflight.gitconfig"
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
git config --file "$preflight_config" --add llmctx.publish 'not-a-map'
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/first.md" ]] ||
  fail "a malformed map did not fail before all writes (exit $status): $out"

# Two different sources cannot target the same file, including with --root.
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$preflight_site|first.md"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/first.md" ]] ||
  fail "conflicting destinations did not fail before writes (exit $status): $out"

# A destination path cannot follow a consumer symlink outside its root.
escaped="$tmp/escaped"
mkdir -p "$escaped"
ln -s "$escaped" "$preflight_site/outside"
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$preflight_site|outside/escaped.md"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/first.md" && ! -e "$escaped/escaped.md" ]] ||
  fail "a symlink escape did not fail before writes (exit $status): $out"

# Sources must be tracked regular files within the harness, not private or
# symlinked files that happen to be reachable from its working directory.
printf 'private fixture content\n' >"$harness/private.txt"
ln -s "$harness/$other_source" "$harness/linked.md"
fixture_git -C "$harness" add linked.md
for unsafe_source in private.txt linked.md; do
  git config --file "$preflight_config" --unset-all llmctx.publish
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
  git config --file "$preflight_config" --add llmctx.publish "$unsafe_source|$preflight_site|second.md"
  status=0
  out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
  [[ "$status" == 2 && ! -e "$preflight_site/first.md" && ! -e "$preflight_site/second.md" ]] ||
    fail "an unsafe source did not fail before writes (exit $status): $out"
done

# Reject all malformed path records, even when a previous record is valid.
for invalid in \
  "../source.md|$preflight_site|second.md" \
  "/source.md|$preflight_site|second.md" \
  "$edited_source|relative-root|second.md" \
  "$edited_source|$preflight_site|../second.md" \
  "$edited_source|$preflight_site|/second.md" \
  "$edited_source|$preflight_site|.git/config" \
  "$edited_source|$preflight_site|.GIT/config" \
  "$edited_source|$preflight_site|second.md|extra" \
  "$edited_source|$preflight_site|" \
  "$edited_source|$preflight_site|"$'second\nline.md'; do
  git config --file "$preflight_config" --unset-all llmctx.publish
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
  git config --file "$preflight_config" --add llmctx.publish "$invalid"
  status=0
  out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
  [[ "$status" == 2 && ! -e "$preflight_site/first.md" ]] ||
    fail "an invalid path record did not fail before writes (exit $status): $out"
done

# Private includes work, with spaces in each path field. A repository-local
# mapping cannot add a destination to the private global configuration.
included_site="$(new_site 'included site')"
included_config="$tmp/private included.gitconfig"
global_config="$tmp/including.gitconfig"
printf 'a source with spaces\n' >"$harness/source with spaces.md"
fixture_git -C "$harness" add 'source with spaces.md'
git config --file "$included_config" --add llmctx.publish "source with spaces.md|$included_site|dir with spaces/target.md"
git config --file "$global_config" include.path "$included_config"
fixture_git -C "$harness" config llmctx.publish "$edited_source|$preflight_site|local.md"
out="$(cd "$harness" && GIT_CONFIG_GLOBAL="$global_config" run_sync)"
grep -q 'a source with spaces' "$included_site/dir with spaces/target.md" ||
  fail "an included private mapping with spaces did not sync: $out"
[[ ! -e "$preflight_site/local.md" ]] || fail "repository-local config redirected publication"

# --root can collapse otherwise distinct roots into a conflicting destination.
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$tmp/a/demo|same.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$tmp/b/demo|same.md"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync --consumer demo --root "$preflight_site" 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/same.md" ]] ||
  fail "--root hid conflicting destinations (exit $status): $out"

# Git metadata can live below a consumer under a name other than .git.
# Reject it before an earlier valid destination is changed.
metadata_site="$tmp/metadata-site"
metadata_dir="$metadata_site/git-admin"
mkdir -p "$metadata_site"
fixture_git init -q --separate-git-dir="$metadata_dir" "$metadata_site"
printf 'keep the first destination\n' >"$metadata_site/first.md"
cp "$metadata_site/first.md" "$tmp/metadata-first.before"
cp "$metadata_dir/config" "$tmp/metadata-config.before"
for metadata_target in git-admin/config GIT-ADMIN/config git-admin/hooks/new-hook; do
  git config --file "$preflight_config" --unset-all llmctx.publish
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$metadata_site|first.md"
  git config --file "$preflight_config" --add llmctx.publish "$other_source|$metadata_site|$metadata_target"
  status=0
  out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
  [[ "$status" == 2 ]] &&
    cmp "$metadata_site/first.md" "$tmp/metadata-first.before" >/dev/null &&
    cmp "$metadata_dir/config" "$tmp/metadata-config.before" >/dev/null &&
    [[ ! -e "$metadata_dir/hooks/new-hook" ]] ||
    fail "publication into a separate Git directory did not fail before writes (exit $status): $out"
done

# A similar prefix outside the metadata directory is still a valid target.
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$metadata_site|git-admin-copy/config"
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync)"
[[ -f "$metadata_site/git-admin-copy/config" ]] ||
  fail "a non-metadata sibling target was rejected: $out"

# A linked worktree's common directory can be inside the consumer while its
# own Git directory is only one subdirectory of that common directory.
common_primary="$(new_site metadata-primary)"
fixture_git -C "$common_primary" commit -q --allow-empty -m "worktree seed"
common_linked="$tmp/metadata-linked"
fixture_git -C "$common_primary" worktree add -q -b metadata-linked "$common_linked"
linked_git_dir="$(fixture_git -C "$common_linked" rev-parse --git-dir)"
linked_git_name="$(basename "$linked_git_dir")"
common_store="$common_linked/git-common"
mv "$common_primary/.git" "$common_store"
printf 'gitdir: %s\n' "$common_store" >"$common_primary/.git"
printf 'gitdir: %s/worktrees/%s\n' "$common_store" "$linked_git_name" >"$common_linked/.git"
fixture_git -C "$common_linked" rev-parse --show-toplevel >/dev/null
printf 'keep the linked destination\n' >"$common_linked/first.md"
cp "$common_linked/first.md" "$tmp/common-first.before"
cp "$common_store/config" "$tmp/common-config.before"
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$common_linked|first.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$common_linked|git-common/config"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 ]] &&
  cmp "$common_linked/first.md" "$tmp/common-first.before" >/dev/null &&
  cmp "$common_store/config" "$tmp/common-config.before" >/dev/null ||
  fail "publication into a worktree common directory did not fail before writes (exit $status): $out"

# Existing non-directory parents invalidate the map before any sync.
file_parent_site="$(new_site file-parent-site)"
printf 'keep the earlier destination\n' >"$file_parent_site/first.md"
cp "$file_parent_site/first.md" "$tmp/file-parent-first.before"
mkdir -p "$file_parent_site/nested"
for file_parent in blocker nested/blocker; do
  printf 'keep the parent file\n' >"$file_parent_site/$file_parent"
  cp "$file_parent_site/$file_parent" "$tmp/file-parent.before"
  git config --file "$preflight_config" --unset-all llmctx.publish
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$file_parent_site|first.md"
  git config --file "$preflight_config" --add llmctx.publish "$other_source|$file_parent_site|$file_parent/child.md"
  status=0
  out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
  [[ "$status" == 2 ]] &&
    cmp "$file_parent_site/first.md" "$tmp/file-parent-first.before" >/dev/null &&
    cmp "$file_parent_site/$file_parent" "$tmp/file-parent.before" >/dev/null ||
    fail "a non-directory parent did not fail before writes (exit $status): $out"
done

# Ancestor/descendant file targets conflict in either registration order.
for order in parent-first child-first; do
  git config --file "$preflight_config" --unset-all llmctx.publish
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
  if [[ "$order" == parent-first ]]; then
    first=collision second=collision/child.md
  else
    first=collision/child.md second=collision
  fi
  git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|$first"
  git config --file "$preflight_config" --add llmctx.publish "$other_source|$preflight_site|$second"
  status=0
  out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
  [[ "$status" == 2 && ! -e "$preflight_site/first.md" && ! -e "$preflight_site/collision" ]] ||
    fail "ancestor targets ($order) did not fail before writes (exit $status): $out"
done

# Existing directories are not file targets: mv must never put a temporary
# publication file inside one and report that the requested file was synced.
mkdir -p "$preflight_site/existing-directory"
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|first.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$preflight_site|existing-directory"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/first.md" && -z "$(ls -A "$preflight_site/existing-directory")" ]] ||
  fail "a directory target did not fail before writes (exit $status): $out"

# Case-only destination differences are rejected on every platform, even
# before either file exists on a case-insensitive volume.
git config --file "$preflight_config" --unset-all llmctx.publish
git config --file "$preflight_config" --add llmctx.publish "$edited_source|$preflight_site|Case.md"
git config --file "$preflight_config" --add llmctx.publish "$other_source|$preflight_site|case.md"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && ! -e "$preflight_site/Case.md" && ! -e "$preflight_site/case.md" ]] ||
  fail "case-only destination differences did not fail before writes (exit $status): $out"

# A config read error is an error, rather than an empty successful map.
printf '[broken\n' >"$preflight_config"
status=0
out="$(GIT_CONFIG_GLOBAL="$preflight_config" run_sync 2>&1)" || status=$?
[[ "$status" == 2 && "$out" == *'cannot read global llmctx.publish'* ]] ||
  fail "a configuration read error was treated as an empty map: $out"

# A destination under a directory whose name holds an apostrophe (#723).
# sync_block's cleanup trap used to wrap the staged file's path in single
# quotes, so the trap was invalid shell there: bash reported a "return trap"
# error and, under publish-sync's set -e, ended it with status 2. The command
# substitution below turns set -e off, so that error message is what this
# case catches.
quote_dir="$tmp/o'neil"
mkdir -p "$quote_dir"
status=0
out="$( (
  sync_block "rules/handoff-and-briefs.md" "$src" "$quote_dir/mirror.md"
  echo "returned"
) 2>&1)" || status=$?
[[ "$status" == 0 && "$out" == *returned* ]] ||
  fail "sync_block failed under a path with an apostrophe (status $status): $out"
[[ "$out" != *"return trap"* ]] || fail "sync_block's cleanup trap failed under a path with an apostrophe: $out"
grep -q 'new body line two' "$quote_dir/mirror.md" || fail "sync_block did not write under a path with an apostrophe"
leftover="$(find "$quote_dir" -name '.llmctx-publish.*' -print)"
[[ -z "$leftover" ]] || fail "a staged publish file was left behind: $leftover"

echo "publish-sync tests: passed"
