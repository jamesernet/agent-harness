#!/usr/bin/env bash
set -euo pipefail

# Cover for bin/worktree.sh's layout maths.
#
# Why it exists: two regressions, both silent.
#
# 1. The parent directory was spelled "<repo>.worktrees" here while every
#    repo-local helper and the rest of the estate used "<repo>-worktrees". The
#    hyphen won, so `new` must write there while `path`/`rm` still find the dot
#    copies already on disk — otherwise the existing worktrees stop being
#    manageable by the tool that made them.
# 2. The root was resolved with `--show-toplevel`, which returns the worktree
#    you are standing in. Since the whole point is one session per worktree,
#    running the helper from inside one computed a parent nested under that
#    worktree. Observed 2026-11-10.
# 3. The fix for (2) anchored on --git-common-dir, which in a SUBMODULE checkout
#    is <outer>/.git/modules/<sub>, so the parent landed INSIDE the
#    superproject's .git. The root is now asserted from --show-toplevel unless
#    the checkout is a linked worktree, and a linked worktree whose shared git
#    dir is not a ".git" beside a checkout is refused. Observed 2026-11-11.
#
# Isolation: every repository here is created under $tmp, so the real
# repository's worktree list is never touched.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
WT="$SRC/bin/worktree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-worktree-test.XXXXXX")"
# -P: git reports physical paths, so compare physical ones (/var is a symlink
# to /private/var on macOS, and a logical pwd here would never match).
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "worktree test failed: $*" >&2
  exit 1
}

repo="$tmp/org/demo"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m "root"

# `new` writes to the hyphen, and flattens the slug.
(cd "$repo" && "$WT" new feature/a-slice >/dev/null)
[[ -d "$tmp/org/demo-worktrees/feature-a-slice" ]] ||
  fail "new did not create <repo>-worktrees/<slug>"
[[ ! -d "$tmp/org/demo.worktrees" ]] ||
  fail "new created the legacy dot parent"
[[ "$(git -C "$repo" rev-parse feature/a-slice)" == "$(git -C "$repo" rev-parse main)" ]] ||
  fail "new without an upstream did not start from HEAD"

# `path` agrees with where `new` put it.
got="$(cd "$repo" && "$WT" path feature/a-slice)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-a-slice" ]] ||
  fail "path disagreed with new: $got"

# A branch with no worktree anywhere resolves to the hyphen.
got="$(cd "$repo" && "$WT" path feature/never-made)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-never-made" ]] ||
  fail "path for an absent worktree was not the hyphen: $got"

# A worktree already on disk under the legacy dot parent is still found, which
# is what lets those drain instead of needing a migration.
git -C "$repo" worktree add -q -b legacy/slice \
  "$tmp/org/demo.worktrees/legacy-slice" main
got="$(cd "$repo" && "$WT" path legacy/slice)"
[[ "$got" = "$tmp/org/demo.worktrees/legacy-slice" ]] ||
  fail "path did not resolve the legacy dot layout: $got"

# Run from INSIDE a worktree: the parent must still be beside the main
# checkout, never nested under the worktree.
got="$(cd "$tmp/org/demo-worktrees/feature-a-slice" && "$WT" path feature/other)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-other" ]] ||
  fail "path from inside a worktree nested the parent: $got"

# ...and from a subdirectory of a worktree, where --git-common-dir is relative.
mkdir -p "$tmp/org/demo-worktrees/feature-a-slice/nested/deeper"
got="$(cd "$tmp/org/demo-worktrees/feature-a-slice/nested/deeper" && "$WT" path feature/other)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-other" ]] ||
  fail "path from a worktree subdirectory was wrong: $got"

# ...and from a subdirectory of the main checkout.
mkdir -p "$repo/sub/dir"
got="$(cd "$repo/sub/dir" && "$WT" path feature/other)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-other" ]] ||
  fail "path from a main-checkout subdirectory was wrong: $got"

# `rm` removes the legacy copy, at its real location, and keeps the branch.
(cd "$repo" && "$WT" rm legacy/slice >/dev/null)
[[ ! -d "$tmp/org/demo.worktrees/legacy-slice" ]] ||
  fail "rm did not remove the legacy worktree"
git -C "$repo" show-ref --verify --quiet refs/heads/legacy/slice ||
  fail "rm deleted the branch, which it must keep"

# Outside a repository the script must fail, not invent a path. Anchoring the
# root on --git-common-dir put the substitution inside a larger string, where
# set -e cannot see it fail: `cd "/.."` succeeds, so the script printed
# "///-worktrees/<slug>" and exited 0. The zsh `wt` wrapper guards on the path
# existing, so a caller who ran this from the wrong directory got silence.
outside="$tmp/not-a-repo"
mkdir -p "$outside"
status=0
out="$(cd "$outside" && "$WT" path some/branch 2>/dev/null)" || status=$?
[[ "$status" -ne 0 ]] ||
  fail "path outside a repository exited 0 and printed: $out"
[[ -z "$out" ]] ||
  fail "path outside a repository invented a location: $out"

# A bare repository has no checkout for a worktree to sit beside, and must be
# refused rather than answered. --git-common-dir returns "." there, so anchoring
# on it alone put the parent one level ABOVE the bare repo and exited 0 — the
# same invented-path failure as the out-of-repo case, reached through a repo that
# does exist.
bare="$tmp/bare.git"
git init -q --bare "$bare"
status=0
out="$(cd "$bare" && "$WT" path some/branch 2>/dev/null)" || status=$?
[[ "$status" -ne 0 ]] ||
  fail "path in a bare repository exited 0 and printed: $out"
[[ -z "$out" ]] ||
  fail "path in a bare repository invented a location: $out"

# A submodule's own checkout IS a main checkout, so its worktrees land beside
# it (<outer>/sub-worktrees), exactly as main behaved -- never under the
# superproject's .git, which is where anchoring on --git-common-dir
# (<outer>/.git/modules/sub, parent <outer>/.git/modules) put them.
# protocol.file.allow: git >= 2.38.1 refuses file:// submodules by default.
sub_origin="$tmp/sub-origin"
git init -q -b main "$sub_origin"
git -C "$sub_origin" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m "sub root"
outer="$tmp/org/outer"
mkdir -p "$outer"
git -C "$outer" init -q -b main
git -C "$outer" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m "outer root"
git -C "$outer" -c protocol.file.allow=always submodule add -q "$sub_origin" sub
git -C "$outer" -c user.email=t@example.com -c user.name=t \
  commit -q -m "add sub"
got="$(cd "$outer/sub" && "$WT" path feature/x)"
[[ "$got" = "$tmp/org/outer/sub-worktrees/feature-x" ]] ||
  fail "path from a submodule checkout was not beside the submodule: $got"
mkdir -p "$outer/sub/deep/er"
got="$(cd "$outer/sub/deep/er" && "$WT" path feature/x)"
[[ "$got" = "$tmp/org/outer/sub-worktrees/feature-x" ]] ||
  fail "path from a submodule subdirectory was wrong: $got"
(cd "$outer/sub" && "$WT" new feature/x >/dev/null)
[[ -d "$tmp/org/outer/sub-worktrees/feature-x" ]] ||
  fail "new from a submodule did not create <outer>/sub-worktrees/<slug>"
[[ ! -e "$outer/.git/modules-worktrees" ]] ||
  fail "new from a submodule wrote inside the superproject's .git"

# A linked worktree OF a submodule has a shared git dir that is not a ".git"
# beside any checkout, so there is nowhere honest to lay out worktrees. It
# must refuse by name rather than answer -- this is the only input that
# reaches the refusal, so it is what keeps that branch from being dead code.
git -C "$outer/sub" worktree add -q -b sub/linked "$tmp/sub-linked" main
status=0
out="$(cd "$tmp/sub-linked" && "$WT" path some/branch 2>"$tmp/sub-linked.err")" || status=$?
[[ "$status" -ne 0 ]] ||
  fail "path from a linked worktree of a submodule exited 0 and printed: $out"
[[ -z "$out" ]] ||
  fail "path from a linked worktree of a submodule invented a location: $out"
grep -q submodule "$tmp/sub-linked.err" ||
  fail "the refusal did not say why: $(cat "$tmp/sub-linked.err")"

# Entered through a symlink, the answer is still the physical path, because
# that is the spelling git records and `git worktree remove` matches against.
ln -s "$repo" "$tmp/via-link"
got="$(cd "$tmp/via-link" && "$WT" path feature/other)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-other" ]] ||
  fail "path entered via a symlink was not the physical path: $got"

# An exported GIT_DIR from somewhere else must not make the cwd a work tree.
# rev-parse honours GIT_DIR over discovery, so from a directory with no .git
# and GIT_DIR naming the demo repository, --show-toplevel returned the cwd and
# the script invented a parent beside it, exit 0. Found by the review of #83,
# pre-existing on main, filed as #94.
elsewhere="$tmp/elsewhere"
mkdir -p "$elsewhere"
status=0
out="$(cd "$elsewhere" && GIT_DIR="$repo/.git" "$WT" path some/branch 2>/dev/null)" || status=$?
[[ "$status" -ne 0 ]] ||
  fail "path with an exported GIT_DIR exited 0 and printed: $out"
[[ -z "$out" ]] ||
  fail "path with an exported GIT_DIR invented a location: $out"
# ...and inside the repository an exported GIT_DIR changes nothing.
got="$(cd "$repo" && GIT_DIR="$repo/.git" GIT_WORK_TREE="$repo" "$WT" path feature/other)"
[[ "$got" = "$tmp/org/demo-worktrees/feature-other" ]] ||
  fail "path inside the repository with GIT_DIR exported was wrong: $got"

# A protected checkout can lag behind its upstream. Creating a feature must
# use the freshly fetched commit without moving the local protected branch.
fresh_remote="$tmp/fresh-origin.git"
fresh_seed="$tmp/fresh-seed"
fresh_repo="$tmp/org/fresh"
git init -q --bare "$fresh_remote"
git init -q -b main "$fresh_seed"
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m root
git -C "$fresh_seed" remote add origin "$fresh_remote"
git -C "$fresh_seed" push -q -u origin main
git clone -q --branch main "$fresh_remote" "$fresh_repo"
fresh_local="$(git -C "$fresh_repo" rev-parse HEAD)"
# A same-named tag must not change the identity of the protected branch.
git -C "$fresh_repo" tag main "$fresh_local"
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m remote-advanced
git -C "$fresh_seed" push -q origin main
fresh_tip="$(git -C "$fresh_seed" rev-parse HEAD)"
git -C "$fresh_seed" branch unrelated
git -C "$fresh_seed" push -q origin unrelated
git -C "$fresh_seed" tag remote-tag
git -C "$fresh_seed" push -q origin refs/tags/remote-tag
(cd "$fresh_repo" && "$WT" new feature/fresh >/dev/null 2>"$tmp/fresh.err")
[[ "$(git -C "$fresh_repo" rev-parse feature/fresh)" == "$fresh_tip" ]] ||
  fail "new from a stale protected checkout did not start at the remote commit"
[[ "$(git -C "$fresh_repo" rev-parse refs/heads/main)" == "$fresh_local" ]] ||
  fail "new moved the local protected branch"
[[ -z "$(git -C "$fresh_repo" for-each-ref --format='%(upstream)' refs/heads/feature/fresh)" ]] ||
  fail "new made the feature branch track its protected upstream"
[[ -z "$(git -C "$fresh_repo" for-each-ref --format='%(refname)' refs/remotes/origin/unrelated)" ]] ||
  fail "new fetched an unrelated remote branch"
if git -C "$fresh_repo" show-ref --verify --quiet refs/tags/remote-tag; then
  fail "new fetched a remote tag"
fi

# Unpublished commits must not be silently dropped from the new base.
git -C "$fresh_repo" merge -q --ff-only origin/main
git -C "$fresh_repo" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m local-only
fresh_ahead="$(git -C "$fresh_repo" rev-parse HEAD)"
(cd "$fresh_repo" && "$WT" new feature/local-ahead >/dev/null 2>"$tmp/ahead.err")
[[ "$(git -C "$fresh_repo" rev-parse feature/local-ahead)" == "$fresh_ahead" ]] ||
  fail "new dropped unpublished local commits from its base"
grep -q 'local.*commits.*upstream' "$tmp/ahead.err" ||
  fail "new did not explain why it kept a local-ahead protected branch"

# An unreachable remote keeps offline work possible and preserves local HEAD.
git -C "$fresh_repo" remote set-url origin "$tmp/unreachable.git"
status=0
(cd "$fresh_repo" && "$WT" new feature/offline >/dev/null 2>"$tmp/offline.err") || status=$?
[[ "$status" == 0 ]] || fail "new failed offline: $(cat "$tmp/offline.err")"
[[ "$(git -C "$fresh_repo" rev-parse feature/offline)" == "$fresh_ahead" ]] ||
  fail "offline new did not use local HEAD"
[[ "$(grep -c 'start point.*not checked.*remote' "$tmp/offline.err")" == 1 ]] ||
  fail "offline new did not print one unchecked-remote warning"
git -C "$fresh_repo" remote set-url origin "$fresh_remote"

# Explicit bases, existing branches and feature stacking do not fetch.
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m remote-advanced-again
git -C "$fresh_seed" push -q origin main
fresh_next="$(git -C "$fresh_seed" rev-parse HEAD)"
(cd "$fresh_repo" && "$WT" new feature/explicit "$fresh_local" >/dev/null 2>&1)
[[ "$(git -C "$fresh_repo" rev-parse feature/explicit)" == "$fresh_local" ]] ||
  fail "new ignored an explicit start point"
[[ "$(git -C "$fresh_repo" rev-parse origin/main)" == "$fresh_tip" ]] ||
  fail "new fetched despite an explicit start point"
git -C "$fresh_repo" branch feature/reuse "$fresh_local"
(cd "$fresh_repo" && "$WT" new feature/reuse >/dev/null 2>&1)
[[ "$(git -C "$fresh_repo" rev-parse feature/reuse)" == "$fresh_local" ]] ||
  fail "new moved an existing branch"
[[ "$(git -C "$fresh_repo" rev-parse origin/main)" == "$fresh_tip" ]] ||
  fail "new fetched for an existing branch"
fresh_stack="$tmp/org/fresh-worktrees/feature-local-ahead"
git -C "$fresh_stack" branch --set-upstream-to=origin/main >/dev/null
(cd "$fresh_stack" && "$WT" new feature/stacked >/dev/null 2>&1)
[[ "$(git -C "$fresh_repo" rev-parse feature/stacked)" == "$fresh_ahead" ]] ||
  fail "new did not stack from the current feature branch"
[[ "$(git -C "$fresh_repo" rev-parse origin/main)" == "$fresh_tip" ]] ||
  fail "new fetched from a non-protected feature branch with an upstream"

# Stacking still starts at HEAD, but new says so on stderr, naming the branch,
# its commit and the trunk to pass instead (#455). It stays quiet when a start
# point is given and when the current branch is protected.
ahead_short="$(git -C "$fresh_repo" rev-parse --short "$fresh_ahead")"
(cd "$fresh_stack" && "$WT" new feature/stacked-warned >"$tmp/stacked.out" 2>"$tmp/stacked.err")
[[ "$(git -C "$fresh_repo" rev-parse feature/stacked-warned)" == "$fresh_ahead" ]] ||
  fail "the base warning changed the base new chose"
base_line="worktree.sh new: starting from feature/local-ahead at $ahead_short, which is not a protected branch; pass a start point (for example origin/main) to start from the trunk."
[[ "$(grep -cxF "$base_line" "$tmp/stacked.err")" == 1 ]] ||
  fail "new did not warn once that it stacked on a non-protected branch: $(cat "$tmp/stacked.err")"
if grep -q 'starting from' "$tmp/stacked.out"; then fail "the base warning went to stdout"; fi
(cd "$fresh_stack" && "$WT" new feature/stacked-explicit "$fresh_ahead" >/dev/null 2>"$tmp/stacked-explicit.err")
if grep -q 'starting from' "$tmp/stacked-explicit.err"; then fail "new warned about its base despite an explicit start point"; fi
if grep -q 'starting from' "$tmp/fresh.err" "$tmp/ahead.err"; then fail "new warned about its base from a protected branch"; fi
git -C "$fresh_stack" checkout -q --detach
(cd "$fresh_stack" && "$WT" new feature/from-detached >/dev/null 2>"$tmp/detached.err")
git -C "$fresh_stack" checkout -q feature/local-ahead
[[ "$(git -C "$fresh_repo" rev-parse feature/from-detached)" == "$fresh_ahead" ]] ||
  fail "the base warning changed the base new chose from a detached HEAD"
grep -qxF "worktree.sh new: starting from detached HEAD at $ahead_short, which is not a protected branch; pass a start point (for example origin/main) to start from the trunk." "$tmp/detached.err" ||
  fail "new did not name the commit when it started from a detached HEAD: $(cat "$tmp/detached.err")"
# The example resolves: a protected branch whose upstream is gone falls back to
# a remote-tracking ref of its name.
git -C "$fresh_repo" config branch.main.merge refs/heads/gone
(cd "$fresh_stack" && "$WT" new feature/gone-upstream >/dev/null 2>"$tmp/gone.err")
git -C "$fresh_repo" config branch.main.merge refs/heads/main
grep -qF '(for example origin/main)' "$tmp/gone.err" ||
  fail "the base warning named an upstream that does not resolve: $(cat "$tmp/gone.err")"
# An unborn branch has no commit to name, so no base line is printed.
git init -q -b feat "$tmp/unborn"
(cd "$tmp/unborn" && "$WT" new feature/from-unborn >/dev/null 2>"$tmp/unborn.err") || true
if grep -q 'starting from' "$tmp/unborn.err"; then fail "new printed a base line for an unborn HEAD"; fi

# Local commits are retained when both the local and remote branches moved.
(cd "$fresh_repo" && "$WT" new feature/diverged >/dev/null 2>"$tmp/diverged.err")
[[ "$(git -C "$fresh_repo" rev-parse origin/main)" == "$fresh_next" ]] ||
  fail "new did not refresh a diverged branch's upstream"
[[ "$(git -C "$fresh_repo" rev-parse feature/diverged)" == "$fresh_ahead" ]] ||
  fail "new dropped local commits when the upstream diverged"
grep -q 'local.*commits.*upstream' "$tmp/diverged.err" ||
  fail "new did not explain its diverged local base"

# The committed policy chooses a non-main protected branch. Its upstream can
# have a different branch name and a remote other than origin.
git -C "$fresh_seed" checkout -q -b release
printf '%s\n' '{"schemaVersion":1,"protectedBranches":["staging"]}' >"$fresh_seed/.llmctx.json"
git -C "$fresh_seed" add .llmctx.json
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q -m staging-policy
git -C "$fresh_seed" push -q -u origin release
custom_repo="$tmp/org/custom"
git clone -q --branch release "$fresh_remote" "$custom_repo"
git -C "$custom_repo" remote rename origin upstream
git -C "$custom_repo" branch -m staging
custom_local="$(git -C "$custom_repo" rev-parse HEAD)"
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m release-advanced
git -C "$fresh_seed" push -q origin release
custom_tip="$(git -C "$fresh_seed" rev-parse HEAD)"
(cd "$custom_repo" && "$WT" new feature/custom >/dev/null 2>&1)
[[ "$(git -C "$custom_repo" rev-parse feature/custom)" == "$custom_tip" ]] ||
  fail "new did not use the configured protected branch's named upstream"
[[ "$(git -C "$custom_repo" rev-parse staging)" == "$custom_local" ]] ||
  fail "new moved the custom protected branch"
# The base warning names the policy's trunk by its upstream, not origin/main.
(cd "$tmp/org/custom-worktrees/feature-custom" && "$WT" new feature/custom-stacked >/dev/null 2>"$tmp/custom-stacked.err")
grep -qF '(for example upstream/release)' "$tmp/custom-stacked.err" ||
  fail "the base warning did not name the configured trunk: $(cat "$tmp/custom-stacked.err")"
# Where a branch key does not resolve, new still reads the configured list
# (#484): from staging it checks staging against its upstream, and says which
# branches it treats as protected.
git -C "$custom_repo" config llmctx.branchPolicy stirct
git -C "$fresh_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m release-advanced-again
git -C "$fresh_seed" push -q origin release
custom_next="$(git -C "$fresh_seed" rev-parse refs/heads/release)"
(cd "$custom_repo" && "$WT" new feature/custom-bad-key >/dev/null 2>"$tmp/custom-bad-key.err")
[[ "$(git -C "$custom_repo" rev-parse feature/custom-bad-key)" == "$custom_next" ]] ||
  fail "new did not check the configured protected branch against its upstream when a branch key did not resolve"
grep -q 'worktree.sh new: invalid.*branchPolicy.*treating staging as protected' "$tmp/custom-bad-key.err" ||
  fail "new did not name the configured list it treats as protected: $(cat "$tmp/custom-bad-key.err")"
git -C "$custom_repo" config --unset llmctx.branchPolicy

# A bad value in a key the branch check does not read leaves the check on
# (#369): only the four branch keys can stop the protected list resolving.
typo_remote="$tmp/typo-origin.git"
typo_seed="$tmp/typo-seed"
typo_repo="$tmp/org/typo"
git init -q --bare "$typo_remote"
git init -q -b main "$typo_seed"
printf '%s\n' '{"schemaVersion":1,"mergePolicy":"review_and_merge"}' >"$typo_seed/.llmctx.json"
git -C "$typo_seed" add .llmctx.json
git -C "$typo_seed" -c user.email=t@example.com -c user.name=t commit -q -m typo-policy
git -C "$typo_seed" remote add origin "$typo_remote"
git -C "$typo_seed" push -q -u origin main
git clone -q --branch main "$typo_remote" "$typo_repo"
typo_local="$(git -C "$typo_repo" rev-parse HEAD)"
git -C "$typo_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m remote-advanced
git -C "$typo_seed" push -q origin main
typo_tip="$(git -C "$typo_seed" rev-parse HEAD)"
(cd "$typo_repo" && "$WT" new feature/typo >/dev/null 2>"$tmp/typo.err")
[[ "$(git -C "$typo_repo" rev-parse feature/typo)" == "$typo_tip" ]] ||
  fail "a misspelt mergePolicy stopped new checking the protected branch against its remote"
if grep -q 'worktree.sh new:' "$tmp/typo.err"; then
  fail "new complained about a key it does not read: $(cat "$tmp/typo.err")"
fi

# When the branch keys themselves do not resolve, new says so in one line and
# checks main and master, as status measures against them.
printf '%s\n' '{"schemaVersion":1,"branchPolicy":"stirct"}' >"$typo_repo/.llmctx.json"
git -C "$typo_seed" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m remote-advanced-again
git -C "$typo_seed" push -q origin main
typo_next="$(git -C "$typo_seed" rev-parse HEAD)"
(cd "$typo_repo" && "$WT" new feature/bad-branch-key >/dev/null 2>"$tmp/bad-branch-key.err")
[[ "$(git -C "$typo_repo" rev-parse feature/bad-branch-key)" == "$typo_next" ]] ||
  fail "new did not check main against its remote when the policy did not resolve"
[[ "$(git -C "$typo_repo" rev-parse refs/heads/main)" == "$typo_local" ]] ||
  fail "new moved the local protected branch when the policy did not resolve"
if [[ "$(grep -c 'worktree.sh new:' "$tmp/bad-branch-key.err")" != 1 ]] ||
  ! grep -q 'worktree.sh new: invalid branchPolicy.*main master' "$tmp/bad-branch-key.err"; then
  fail "new did not say in one line that the policy did not resolve: $(cat "$tmp/bad-branch-key.err")"
fi

# --- reclaim (#281) -------------------------------------------------------------
#
# One repository, one worktree per case in #281's "done means", and a gh shim
# that reports which branches merged. A dry run across the registry first, which
# must change nothing; then --apply, checked case by case.

rc_repo="$tmp/org/rc"
rc_wts="$tmp/org/rc-worktrees"
mkdir -p "$rc_repo" "$tmp/fakebin"
git -C "$rc_repo" init -q -b main
printf 'node_modules/\n.next/\n.venv/\n.env.local\n.claude/\n' >"$rc_repo/.gitignore"
echo app >"$rc_repo/app.txt"
git -C "$rc_repo" add .gitignore app.txt
git -C "$rc_repo" -c user.email=t@example.com -c user.name=t commit -q -m "root"
# Untracked files hidden from a plain `git status`: "clean" must not trust it.
git -C "$rc_repo" config status.showUntrackedFiles no

rc_new() { # rc_new <branch>: a worktree with one commit of its own
  local w="$rc_wts/${1//\//-}"
  (cd "$rc_repo" && "$WT" new "$1" >/dev/null 2>&1)
  echo "$1" >"$w/work.txt"
  git -C "$w" add work.txt
  git -C "$w" -c user.email=t@example.com -c user.name=t commit -q -m "$1"
}
rc_build() { # rc_build <worktree>: ignored build output, as an install leaves it
  mkdir -p "$1/node_modules/pkg" "$1/.next/cache"
  echo dep >"$1/node_modules/pkg/index.js"
  echo out >"$1/.next/cache/page"
}
rc_age() { # rc_age <worktree>: nothing in it, nor its HEAD or reflog, changed lately
  local gd
  gd="$(git -C "$1" rev-parse --absolute-git-dir)"
  find "$1" -exec touch -t 202001010000 {} +
  touch -t 202001010000 "$gd/HEAD" "$gd/logs/HEAD"
}

rc_new feature/squashed
rc_build "$rc_wts/feature-squashed"
echo SECRET=1 >"$rc_wts/feature-squashed/.env.local"
# Merged worktrees are aged: removal also needs the idle period (#311).
rc_age "$rc_wts/feature-squashed"
rc_new feature/local
rc_build "$rc_wts/feature-local"
rc_age "$rc_wts/feature-local"
rc_new feature/dirty
rc_build "$rc_wts/feature-dirty"
echo draft >"$rc_wts/feature-dirty/draft.txt"
rc_age "$rc_wts/feature-dirty"
rc_new feature/notign
rc_build "$rc_wts/feature-notign"
mkdir -p "$rc_wts/feature-notign/.venv"
echo keep >"$rc_wts/feature-notign/.venv/keep"
git -C "$rc_wts/feature-notign" add -f .venv/keep
git -C "$rc_wts/feature-notign" -c user.email=t@example.com -c user.name=t commit -q -m "tracked under an ignored name"
rc_age "$rc_wts/feature-notign"
rc_new feature/locked
git -C "$rc_repo" worktree lock --reason "agent worktree" "$rc_wts/feature-locked"
rc_age "$rc_wts/feature-locked"
rc_new feature/live
(cd "$rc_repo" && "$WT" new feature/fresh >/dev/null 2>&1)
# merged, but holding an untracked file the repository's config hides
rc_new feature/hidden
echo notes >"$rc_wts/feature-hidden/notes.txt"
# detached at main, nothing tracked changed lately, an ignored file written today:
# idleness must never remove it, because removal takes ignored files with it
git -C "$rc_repo" worktree add -q --detach "$rc_wts/detached-idle" main
rc_age "$rc_wts/detached-idle"
echo DB=1 >"$rc_wts/detached-idle/.env.local"
# idle, with a fresh dirty agent worktree nested under its ignored .claude/
rc_new feature/nest
rc_build "$rc_wts/feature-nest"
rc_age "$rc_wts/feature-nest"
git -C "$rc_repo" worktree add -q -b agent/n "$rc_wts/feature-nest/.claude/worktrees/n" main
rc_build "$rc_wts/feature-nest/.claude/worktrees/n"
echo wip >"$rc_wts/feature-nest/.claude/worktrees/n/wip.txt"
# merged, holding a clean agent worktree under its ignored .claude/: removing
# the outer tree would take the nested one with it
rc_new feature/outer
git -C "$rc_repo" worktree add -q -b agent/y "$rc_wts/feature-outer/.claude/worktrees/y" main
echo unsaved >"$rc_wts/feature-outer/.claude/worktrees/y/notes.txt"
git -C "$rc_wts/feature-outer/.claude/worktrees/y" add notes.txt
rc_age "$rc_wts/feature-outer"
# idle, its .venv holding an editable VCS checkout with uncommitted work, as
# `pip install -e git+...` leaves one under <venv>/src
rc_new feature/venvrepo
rc_build "$rc_wts/feature-venvrepo"
git init -q "$rc_wts/feature-venvrepo/.venv/src/pkg"
echo notes >"$rc_wts/feature-venvrepo/.venv/src/pkg/notes.txt"
rc_age "$rc_wts/feature-venvrepo"
# merged, the same editable checkout under its .venv: removal would take it
rc_new feature/venvmerged
git init -q "$rc_wts/feature-venvmerged/.venv/src/pkg"
echo notes >"$rc_wts/feature-venvmerged/.venv/src/pkg/notes.txt"
rc_age "$rc_wts/feature-venvmerged"
# merged, with a submodule: git worktree remove always refuses it
rc_new feature/sub
git -C "$rc_wts/feature-sub" -c protocol.file.allow=always submodule add -q "$sub_origin" sub
git -C "$rc_wts/feature-sub" -c user.email=t@example.com -c user.name=t commit -q -m "submodule"
rc_age "$rc_wts/feature-sub"
# merged, holding a plain repository cloned into an ignored folder
rc_new feature/outer-repo
git init -q "$rc_wts/feature-outer-repo/.claude/clone"
echo local >"$rc_wts/feature-outer-repo/.claude/clone/work.txt"
rc_age "$rc_wts/feature-outer-repo"
# merged and clean, but touched lately: a quiet thread between turns (#311)
rc_new feature/recent-merged
# two per-task folders, as Codex lays them out: one keeps data beside its
# checkout, the other holds only the checkout and goes once it is removed
rc_tasks="$tmp/agent-home/worktrees"
for task in task-a task-b; do
  git -C "$rc_repo" worktree add -q -b "agent/$task" "$rc_tasks/$task/rc" main
  echo "$task" >"$rc_tasks/$task/rc/work.txt"
  git -C "$rc_tasks/$task/rc" add work.txt
  git -C "$rc_tasks/$task/rc" -c user.email=t@example.com -c user.name=t commit -q -m "$task"
  rc_age "$rc_tasks/$task/rc"
done
echo capture >"$rc_tasks/task-a/captures.sqlite"
# a task folder whose own parent is read-only: rmdir is refused, and the run
# must still report the removal and carry on
git -C "$rc_repo" worktree add -q -b agent/ro "$tmp/ro/p/a" main
echo ro >"$tmp/ro/p/a/work.txt"
git -C "$tmp/ro/p/a" add work.txt
git -C "$tmp/ro/p/a" -c user.email=t@example.com -c user.name=t commit -q -m ro
rc_age "$tmp/ro/p/a"
# merged and idle when the report is read, then committed to mid-run: a thread
# that finished a turn while reclaim was working through earlier rows
rc_new feature/touched
rc_age "$rc_wts/feature-touched"

# A process whose working directory is inside a merged worktree: a dev server,
# or another agent session.
(cd "$rc_wts/feature-live" && exec sleep 300) &
rc_live_pid=$!
# ...and one whose path lsof cannot print verbatim: under LC_ALL=C it escapes
# a non-ASCII byte, so a byte-for-byte match would miss the process.
rc_new "feature/café"
(cd "$rc_wts/feature-café" && exec sleep 300) &
rc_live_pid2=$!
trap 'kill "$rc_live_pid" "$rc_live_pid2" 2>/dev/null || true; chmod -R u+w "$tmp/ro" 2>/dev/null; rm -rf "$tmp"' EXIT

tip() { git -C "$rc_repo" rev-parse "refs/heads/$1"; }
cat >"$tmp/prs.json" <<JSON
[{"headRefName":"feature/squashed","number":11,"state":"MERGED","headRefOid":"$(tip feature/squashed)"},
 {"headRefName":"feature/locked","number":12,"state":"MERGED","headRefOid":"$(tip feature/locked)"},
 {"headRefName":"feature/live","number":13,"state":"MERGED","headRefOid":"$(tip feature/live)"},
 {"headRefName":"feature/hidden","number":14,"state":"MERGED","headRefOid":"$(tip feature/hidden)"},
 {"headRefName":"feature/venvmerged","number":19,"state":"MERGED","headRefOid":"$(tip feature/venvmerged)"},
 {"headRefName":"feature/sub","number":18,"state":"MERGED","headRefOid":"$(tip feature/sub)"},
 {"headRefName":"feature/outer","number":16,"state":"MERGED","headRefOid":"$(tip feature/outer)"},
 {"headRefName":"feature/outer-repo","number":17,"state":"MERGED","headRefOid":"$(tip feature/outer-repo)"},
 {"headRefName":"feature/recent-merged","number":20,"state":"MERGED","headRefOid":"$(tip feature/recent-merged)"},
 {"headRefName":"agent/task-a","number":21,"state":"MERGED","headRefOid":"$(tip agent/task-a)"},
 {"headRefName":"agent/task-b","number":22,"state":"MERGED","headRefOid":"$(tip agent/task-b)"},
 {"headRefName":"agent/ro","number":23,"state":"MERGED","headRefOid":"$(tip agent/ro)"},
 {"headRefName":"feature/touched","number":24,"state":"MERGED","headRefOid":"$(tip feature/touched)"},
 {"headRefName":"feature/solo","number":25,"state":"MERGED","headRefOid":"$(git -C "$tmp/org/solo" rev-parse refs/heads/feature/solo 2>/dev/null || echo none)"},
 {"headRefName":"feature/café","number":15,"state":"MERGED","headRefOid":"$(tip "feature/café")"}]
JSON
cat >"$tmp/fakebin/gh" <<SHIM
#!/usr/bin/env bash
[[ "\$1 \$2" == "pr list" ]] || { echo "gh shim: unexpected \$*" >&2; exit 1; }
cat "$tmp/prs.json"
SHIM
chmod +x "$tmp/fakebin/gh"
# du runs just before each row is acted on; with RC_TOUCH=1 it commits in
# feature-touched first, as an agent ending a turn mid-run would
RC_REAL_DU="$(command -v du)"
export RC_REAL_DU
cat >"$tmp/fakebin/du" <<'SHIM'
#!/usr/bin/env bash
if [[ "${RC_TOUCH:-}" == 1 ]]; then
  for a; do
    case "$a" in */feature-touched) git -C "$a" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m touch ;; esac
  done
fi
exec "$RC_REAL_DU" "$@"
SHIM
chmod +x "$tmp/fakebin/du"

rc_run() { # rc_run <dir> <reclaim args...>
  local dir="$1"
  shift
  (cd "$dir" && PATH="$tmp/fakebin:$PATH" "$WT" reclaim "$@" 2>&1)
}
rc_line() { # rc_line <output> <action> <branch>: the row for a branch
  awk -v a="$2" -v b="$3" '$1 == a && $3 == b' <<<"$1"
}
rc_snapshot() {
  (cd "$tmp/org" && find rc-worktrees -not -path '*/.git' | LC_ALL=C sort)
}

# Registered, from outside any repository, as a dry run.
git config --global --add llmctx.repo "$rc_repo"
git config --global --add llmctx.repo "$tmp/nowhere"
git config --global --add llmctx.repo relative/path
mkdir -p "$rc_repo/sub"
git config --global --add llmctx.repo "$rc_repo/sub"
before="$(rc_snapshot)"
out="$(rc_run "$outside" --registered)"
[[ "$(rc_snapshot)" == "$before" ]] ||
  fail "reclaim dry run changed the tree: $(diff <(printf '%s\n' "$before") <(rc_snapshot))"
grep -q "^reclaim: $rc_repo (dry run" <<<"$out" ||
  fail "registered dry run did not report the registered repository: $out"
grep -q "^skip: $tmp/nowhere (not the top of a git work tree)" <<<"$out" ||
  fail "registered dry run did not name the unreachable entry: $out"
grep -q "^skip: relative/path (not an absolute path)" <<<"$out" ||
  fail "registered dry run accepted a relative entry: $out"
grep -q "^skip: $rc_repo/sub (not the top of a git work tree)" <<<"$out" ||
  fail "registered dry run swept the repository enclosing a subdirectory entry: $out"
[[ -n "$(rc_line "$out" remove feature/squashed)" ]] ||
  fail "dry run did not list the squash-merged worktree for removal: $out"
[[ -n "$(rc_line "$out" remove feature/locked)" ]] ||
  fail "dry run did not list the locked merged worktree for removal: $out"
[[ -n "$(rc_line "$out" strip feature/local)" ]] ||
  fail "dry run did not list the idle local worktree's build folders: $out"
grep -q dirty <<<"$(rc_line "$out" skip feature/dirty)" ||
  fail "dry run did not skip the dirty worktree as dirty: $out"
grep -q "in use" <<<"$(rc_line "$out" skip feature/live)" ||
  fail "dry run did not skip the worktree a live process is in: $out"
[[ -n "$(rc_line "$out" keep feature/fresh)" ]] ||
  fail "dry run did not keep the fresh worktree: $out"
# git calls a directory holding a tracked file "not ignored" even under an
# ignore rule; the ls-files check behind it is the second line of defence.
grep -q "kept .venv: " <<<"$(rc_line "$out" strip feature/notign)" ||
  fail "dry run did not refuse the .venv holding a tracked file: $out"
grep -q '^reclaimable: ' <<<"$out" || fail "dry run gave no total: $out"
grep -q "merged as PR #20 (merged-exact); active within 14 days" <<<"$(rc_line "$out" keep feature/recent-merged)" ||
  fail "dry run offered to remove a merged worktree touched lately: $out"
grep -q "also deletes ignored .env.local" <<<"$(rc_line "$out" remove feature/squashed)" ||
  fail "dry run did not name the ignored file removal takes: $out"
grep -q dirty <<<"$(rc_line "$out" skip feature/hidden)" ||
  fail "dry run trusted status.showUntrackedFiles=no: $out"
[[ -z "$(rc_line "$out" remove '(detached)')" ]] ||
  fail "dry run removed an idle worktree on idleness alone: $out"
grep -q dirty <<<"$(rc_line "$out" skip agent/n)" ||
  fail "dry run did not skip the nested dirty worktree: $out"
grep -q "holds the worktree $rc_wts/feature-outer/.claude/worktrees/y" <<<"$(rc_line "$out" skip feature/outer)" ||
  fail "dry run offered to remove a worktree holding a nested worktree: $out"
grep -q "holds a repository in ignored .claude" <<<"$(rc_line "$out" skip feature/outer-repo)" ||
  fail "dry run offered to remove a worktree holding a nested repository: $out"
grep -q "kept .venv: holds a git repository" <<<"$(rc_line "$out" strip feature/venvrepo)" ||
  fail "dry run offered to strip a folder holding a repository: $out"
grep -q "holds a repository in ignored .venv" <<<"$(rc_line "$out" skip feature/venvmerged)" ||
  fail "dry run offered to remove a worktree whose .venv holds a repository: $out"
grep -q "holds a submodule" <<<"$(rc_line "$out" skip feature/sub)" ||
  fail "dry run offered a removal git refuses for a submodule: $out"
if grep -q "worktrees/n/node_modules" <<<"$out"; then
  fail "dry run reached into a nested worktree: $out"
fi

out_c="$(cd "$rc_repo" && LC_ALL=C PATH="$tmp/fakebin:$PATH" "$WT" reclaim 2>&1)"
grep -q "in use" <<<"$(rc_line "$out_c" skip "feature/café")" ||
  fail "a live process in a non-ASCII worktree path was missed under LC_ALL=C: $out_c"

# An lsof that fails must not read as "no process anywhere". /proc answers
# on Linux, so this is macOS's path.
if [[ ! -L /proc/self/cwd ]]; then
  mkdir -p "$tmp/badlsof"
  printf '#!/bin/sh\nexit 1\n' >"$tmp/badlsof/lsof"
  chmod +x "$tmp/badlsof/lsof"
  out_bad="$(cd "$rc_repo" && PATH="$tmp/badlsof:$tmp/fakebin:$PATH" "$WT" reclaim 2>&1)"
  grep -q "no worktree can be shown unused" <<<"$out_bad" ||
    fail "a failing lsof was read as no live process: $out_bad"
  [[ -z "$(awk '$1 == "remove" || $1 == "strip"' <<<"$out_bad")" ]] ||
    fail "a failing lsof still offered removals: $out_bad"
fi

local_tip="$(tip feature/local)"
chmod a-w "$tmp/ro"
status=0
out="$(RC_TOUCH=1 rc_run "$rc_repo" --apply)" || status=$?
chmod u+w "$tmp/ro"
[[ "$status" -eq 0 ]] || fail "--apply exited $status with no failed row expected: $out"

# a squash-merged worktree is removed; -d refuses its branch (no upstream, not
# merged to HEAD), and the refusal is reported, never forced
[[ ! -e "$rc_wts/feature-squashed" ]] || fail "--apply did not remove the squash-merged worktree: $out"
grep -q "branch kept: git branch -d refused" <<<"$(rc_line "$out" removed feature/squashed)" ||
  fail "--apply did not report the refused branch -d: $out"
git -C "$rc_repo" show-ref --verify --quiet refs/heads/feature/squashed ||
  fail "--apply deleted a branch git branch -d refuses"

# commits only on this machine stay; only ignored folders go
[[ "$(tip feature/local)" == "$local_tip" && -f "$rc_wts/feature-local/work.txt" ]] ||
  fail "--apply touched the local-only worktree's commits or files: $out"
[[ ! -e "$rc_wts/feature-local/node_modules" && ! -e "$rc_wts/feature-local/.next" ]] ||
  fail "--apply did not strip the idle local worktree's build folders: $out"
[[ -z "$(git -C "$rc_wts/feature-local" status --porcelain)" ]] ||
  fail "stripping left the local worktree dirty"

# a dirty worktree is untouched
[[ -f "$rc_wts/feature-dirty/draft.txt" && -f "$rc_wts/feature-dirty/node_modules/pkg/index.js" ]] ||
  fail "--apply touched the dirty worktree: $out"

# a folder that is not cleanly ignored is untouched
[[ -f "$rc_wts/feature-notign/.venv/keep" ]] ||
  fail "--apply deleted a folder holding a tracked file: $out"
[[ ! -e "$rc_wts/feature-notign/node_modules" ]] ||
  fail "--apply did not strip the ignored folder beside it: $out"

# a locked worktree with no live process is removed
[[ ! -e "$rc_wts/feature-locked" ]] || fail "--apply did not remove the locked worktree: $out"

# a worktree a live process is in, and a fresh one, stay
[[ -d "$rc_wts/feature-live" ]] || fail "--apply removed a worktree a live process is in: $out"
[[ -d "$rc_wts/feature-fresh" ]] || fail "--apply removed a fresh worktree: $out"
[[ -f "$rc_wts/feature-hidden/notes.txt" ]] ||
  fail "--apply deleted an untracked file status.showUntrackedFiles hid: $out"
[[ -f "$rc_wts/feature-outer/.claude/worktrees/y/notes.txt" ]] ||
  fail "--apply deleted a worktree nested in a merged one: $out"
[[ -f "$rc_wts/feature-outer-repo/.claude/clone/work.txt" ]] ||
  fail "--apply deleted a repository nested in a merged one: $out"
[[ -f "$rc_wts/feature-venvrepo/.venv/src/pkg/notes.txt" && ! -e "$rc_wts/feature-venvrepo/node_modules" ]] ||
  fail "--apply took the repository in .venv, or left node_modules beside it: $out"
[[ -f "$rc_wts/feature-venvmerged/.venv/src/pkg/notes.txt" ]] ||
  fail "--apply deleted a repository under a merged worktree's .venv: $out"
[[ -d "$rc_wts/feature-sub" ]] || fail "--apply removed a worktree with a submodule: $out"
[[ -f "$rc_wts/detached-idle/.env.local" ]] ||
  fail "--apply deleted an ignored file in use, on idleness alone: $out"
[[ -f "$rc_wts/feature-nest/.claude/worktrees/n/node_modules/pkg/index.js" ]] ||
  fail "--apply stripped a nested, dirty worktree: $out"
[[ ! -e "$rc_wts/feature-nest/node_modules" ]] ||
  fail "--apply did not strip the idle outer worktree: $out"
[[ -d "$rc_wts/feature-café" ]] || fail "--apply removed a non-ASCII worktree a live process is in: $out"
kill "$rc_live_pid" "$rc_live_pid2" 2>/dev/null || true

# merged but touched lately stays (#311)
[[ -d "$rc_wts/feature-recent-merged" ]] || fail "--apply removed a merged worktree touched lately: $out"
# the per-task folder: data beside the checkout keeps it and is named; an
# emptied one goes
[[ ! -e "$rc_tasks/task-a/rc" && -f "$rc_tasks/task-a/captures.sqlite" ]] ||
  fail "--apply did not remove task-a's checkout, or took the data beside it: $out"
grep -q "1 entry left in $rc_tasks/task-a" <<<"$(rc_line "$out" removed agent/task-a)" ||
  fail "--apply did not name what was left in task-a's folder: $out"
[[ ! -e "$rc_tasks/task-b" ]] || fail "--apply left task-b's emptied folder: $out"
grep -q "empty folder $rc_tasks/task-b removed" <<<"$(rc_line "$out" removed agent/task-b)" ||
  fail "--apply did not report removing task-b's empty folder: $out"
# an rmdir the filesystem refuses is reported, and the run goes on to its total
# Root ignores the read-only bit, so rmdir succeeds there; as in the other
# permission tests, the refusal is only checked for an ordinary user.
if [[ "$(id -u)" != 0 ]]; then
  [[ ! -e "$tmp/ro/p/a" && -d "$tmp/ro/p" ]] || fail "--apply did not remove the read-only-parent worktree: $out"
  grep -q "empty folder $tmp/ro/p kept: rmdir refused" <<<"$(rc_line "$out" removed agent/ro)" ||
    fail "a refused rmdir was not reported on its row: $out"
fi
grep -q '^reclaimed: ' <<<"$out" || fail "a refused rmdir stopped the run before its total: $out"
# touched between the report and the action
grep -q "touched since the report was read" <<<"$(rc_line "$out" skip feature/touched)" ||
  fail "--apply removed a worktree committed to after the report was read: $out"
[[ -d "$rc_wts/feature-touched" ]] || fail "--apply removed feature-touched"

# The shared <repo>-worktrees folder survives even when its last worktree goes.
solo="$tmp/org/solo"
mkdir -p "$solo"
git -C "$solo" init -q -b main
git -C "$solo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m root
(cd "$solo" && "$WT" new feature/solo >/dev/null 2>&1)
git -C "$tmp/org/solo-worktrees/feature-solo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m solo
rc_age "$tmp/org/solo-worktrees/feature-solo"
sed -i.bak "s/\"feature\/solo\",\"number\":25,\"state\":\"MERGED\",\"headRefOid\":\"[^\"]*\"/\"feature\/solo\",\"number\":25,\"state\":\"MERGED\",\"headRefOid\":\"$(git -C "$solo" rev-parse refs/heads/feature/solo)\"/" "$tmp/prs.json"
out_solo="$(rc_run "$solo" --apply)"
[[ ! -e "$tmp/org/solo-worktrees/feature-solo" ]] || fail "--apply did not remove the solo worktree: $out_solo"
[[ -d "$tmp/org/solo-worktrees" ]] || fail "--apply removed the shared <repo>-worktrees folder: $out_solo"
if grep -q "empty folder" <<<"$out_solo"; then
  fail "--apply reported removing the shared <repo>-worktrees folder: $out_solo"
fi

# A worktree on a protected branch is kept, and its row says so, through the
# library's membership test (#484). Where a branch key does not resolve, the
# configured list still counts.
git -C "$solo" config llmctx.protectedBranches "main keep/this"
git -C "$solo" worktree add -q -b keep/this "$tmp/org/solo-worktrees/keep-this" main
for bp in "" stirct; do
  [[ -z "$bp" ]] || git -C "$solo" config llmctx.branchPolicy "$bp"
  out_keep="$(rc_run "$solo")"
  grep -q 'protected branch;' <<<"$(rc_line "$out_keep" keep keep/this)" ||
    fail "reclaim did not keep keep/this as protected (branchPolicy '${bp:-unset}'): $out_keep"
done
git -C "$solo" config --unset llmctx.branchPolicy
git -C "$solo" config --unset llmctx.protectedBranches

# never forced: neither flag appears in the reclaim code, or in the sections after
# the sweep. The sweep section itself only prints a leased delete line for the
# owner to run (#397), so it alone is skipped.
if sed -n '/^# --- reclaim/,/^# --- sweep/p; /^# --- session-name/,/^case "\$cmd"/p' "$WT" |
  grep -nE -- 'branch -D|--force|remove -f'; then
  fail "reclaim code passes --force or -D"
fi

# a bad --idle-days is refused before anything runs
status=0
rc_run "$rc_repo" --idle-days 0 >/dev/null || status=$?
[[ "$status" -ne 0 ]] || fail "--idle-days 0 was accepted"

echo "worktree tests: passed"
