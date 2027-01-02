#!/usr/bin/env bash
# bin/diagram-sources.sh against a fixture repository: a diagram whose cited
# source changed after its baseline is listed, with the commit that changed it,
# and one whose sources did not change is not (#632).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPORT="$SCRIPT_DIR/../bin/diagram-sources.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/diagram-sources-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.test
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.test
# The caller's signing or hook settings are not the fixture's business.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fail() {
  printf 'diagram sources test failed: %s\n' "$*" >&2
  [[ ! -f "$work/out" ]] || sed 's/^/  | /' "$work/out" >&2
  exit 1
}
repo="$work/repo"
git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
commit() { g add -A && g commit -q -m "$1" && g rev-parse --short HEAD; }
run() {
  rc=0
  (cd "$repo/${1:-.}" && bash "$REPORT") >"$work/out" 2>&1 || rc=$?
}
listed() { grep -q -F -- "$1" "$work/out"; }

mkdir -p "$repo/src" "$repo/docs/guide"
echo one >"$repo/src/changed.sh"
echo one >"$repo/src/steady.sh"
echo one >"$repo/src/reverted.sh"
echo one >"$repo/src/removed.sh"
base="$(commit 'Sources as drawn')"

# shellcheck disable=SC2016 # Markdown backticks, not commands
{
  printf '# Fixture\n\n```mermaid\nflowchart LR\n  a --> b\n```\n\n'
  printf '*Baseline: `%s`, `src/changed.sh`.*\n' "$base"
} >"$repo/README.md"
# shellcheck disable=SC2016
{
  printf '# Guide\n\n![Flow](flow.svg)\n\n'
  printf '*Baseline: `%s`. Sources: [steady](../../src/steady.sh), `src/reverted.sh`.*\n\n' "$base"
  printf '~~~mermaid\nflowchart LR\n  c --> d\n~~~\n\n'
  printf '*Baseline: `%s`, [removed](../../src/removed.sh).*\n\n' "$base"
  printf '```mermaid\nflowchart LR\n  e --> f\n```\n\n'
  printf '*Baseline: `%s`, `src/steady.sh`.*\n' "deadbeef"
} >"$repo/docs/guide/page.md"
touch "$repo/docs/guide/flow.svg"
commit 'Diagrams with captions' >/dev/null

echo two >"$repo/src/changed.sh"
commit 'Change a cited source' >/dev/null
echo two >"$repo/src/reverted.sh"
commit 'Change and' >/dev/null
echo one >"$repo/src/reverted.sh"
commit 'revert a cited source' >/dev/null
g rm -q src/removed.sh
commit 'Remove a cited source' >/dev/null
echo two >"$repo/src/uncited.sh"
commit 'Change an uncited file' >/dev/null

run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc, not 0"
listed "2 of 4 diagrams cite a path changed since their baseline; 1 cannot be checked" || fail "the summary miscounts"
listed "README.md:3: baseline $base" || fail "a diagram whose source changed is not listed"
listed "changed: src/changed.sh" || fail "the changed source is not named"
listed "Change a cited source" || fail "the commit that changed the source is not listed"
listed "docs/guide/page.md:7: baseline $base" || fail "a diagram whose linked source was removed is not listed"
listed "changed: src/removed.sh" || fail "a link is not resolved from its page"
listed "Remove a cited source" || fail "the commit that removed the source is not listed"
listed "docs/guide/page.md:3:" && fail "a diagram whose sources did not change, or changed and reverted, is listed"
listed "Change an uncited file" && fail "a commit to an uncited file is listed"
listed "docs/guide/page.md:14: baseline deadbeef does not name exactly one commit in this repository" || fail "an unknown baseline is not reported"
listed "re-check each diagram listed" || fail "the report gives no next step"

# From a subdirectory, the report reads the whole repository.
run docs
listed "README.md:3: baseline $base" || fail "the report depends on the working directory"

# A link that leaves the repository cannot be compared; the report says so
# and still exits 0.
# shellcheck disable=SC2016
printf '![Out](guide/flow.svg)\n\n*Baseline: `%s`, [outside](../../outside.sh).*\n' "$base" >"$repo/docs/out.md"
g add docs/out.md # a page is read once git tracks it
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on a source outside the repository"
listed "docs/out.md:1: git cannot compare its sources (../outside.sh)" || fail "a source outside the repository is not reported"
g rm -q -f docs/out.md

# Nothing changed: nothing is listed and no next step is given.
g rm -q docs/guide/page.md
g commit -q -m 'Drop the guide'
echo one >"$repo/src/changed.sh"
commit 'Restore' >/dev/null
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on a clean repository"
listed "0 of 1 diagrams cite a path changed since their baseline; 0 cannot be checked" || fail "the clean summary miscounts"
listed "re-check" && fail "a clean report asks for a re-check"

(cd "$repo" && bash "$REPORT" extra) >"$work/out" 2>&1 && fail "an argument is accepted"
(cd "$work" && bash "$REPORT") >"$work/out" 2>&1 && fail "a directory outside git is accepted"

# --- every diagram form is seen, and paths are read literally (#681) ---------
repo="$work/forms"
git init -q -b main "$repo"
mkdir -p "$repo/src" "$repo/docs"
for name in quoted html ref spaced 'with space' 'a[1]' a1 'b[1]' b1 steady; do echo one >"$repo/src/$name.sh"; done
base="$(commit 'Sources as drawn')"
# shellcheck disable=SC2016
{
  printf '# Forms\n\n> ```mermaid\n> flowchart LR\n>   a --> b\n> ```\n>\n'
  printf '> *Baseline: `%s`, `src/quoted.sh`.*\n\n' "$base"
  printf '<img src="flow.svg" alt="Flow">\n\n*Baseline: `%s`, `src/html.sh`.*\n\n' "$base"
  printf '![Flow][flow]\n\n*Baseline: `%s`, `src/ref.sh`.*\n\n' "$base"
  printf '![Photo][photo]\n\n*Baseline: `%s`, `src/ref.sh`.*\n\n' "$base"
  printf '[flow]: flow.svg\n[photo]: photo.png\n'
} >"$repo/docs/forms.md"
# shellcheck disable=SC2016
{
  printf '# Paths\n\n![A](flow.svg)\n\n*Baseline: `%s`, `src/spaced.sh`, `src/with space.sh`.*\n\n' "$base"
  printf '![B](flow.svg)\n\n*Baseline: `%s`, [linked](<../src/with space.sh>).*\n\n' "$base"
  printf '![C](flow.svg)\n\n*Baseline: `%s`, [bracketed](../src/a[1].sh).*\n\n' "$base"
  printf '![D](flow.svg)\n\n*Baseline: `%s`, [bracketed](../src/b[1].sh).*\n\n' "$base"
  printf '```mermaid\nflowchart LR\n  open --> end\n\n*Baseline: `%s`, `src/steady.sh`.*\n' "$base"
} >"$repo/docs/paths.md"
touch "$repo/docs/flow.svg" "$repo/docs/photo.png"
commit 'Diagrams in every form' >/dev/null
for name in quoted html ref 'with space' a1 'b[1]'; do echo two >"$repo/src/$name.sh"; done
commit 'Change sources' >/dev/null
echo two >"$repo/src/b1.sh"
commit 'Change b1 only' >/dev/null
# shellcheck disable=SC2016
printf '![Untracked](flow.svg)\n\n*Baseline: `%s`, `src/quoted.sh`.*\n' "$base" >"$repo/docs/untracked.md"

run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on the diagram forms"
listed "docs/forms.md:3: baseline $base" || fail "a Mermaid block inside a blockquote is not seen"
listed "docs/forms.md:10: baseline $base" || fail "an HTML img of an SVG is not seen"
listed "docs/forms.md:14: baseline $base" || fail "a reference-style SVG image is not seen"
listed "docs/forms.md:18:" && fail "a reference-style image that is not an SVG is read as a diagram"
listed "docs/paths.md:3: its caption cites src/with space.sh in a code span" || fail "a code span with a space that names a path is dropped silently"
listed "docs/paths.md:7: baseline $base" || fail "a link in angle brackets is not read"
listed "changed: src/with space.sh" || fail "a source with a space is not named"
listed "docs/paths.md:11:" && fail "a bracket in a cited path is read as a pattern"
listed "docs/paths.md:15: baseline $base" || fail "a changed source with a bracket is not listed"
listed "Change b1 only" && fail "a bracket in a cited path is read as a pattern in the commit list"
listed "docs/paths.md:19: no caption follows it, or its fence is never closed" || fail "an unclosed Mermaid fence is not reported"
listed "docs/untracked.md" && fail "an untracked page is read"
listed "5 of 8 diagrams cite a path changed since their baseline; 2 cannot be checked" || fail "the forms summary miscounts"
rm "$repo/docs/untracked.md"

# A page that cannot be read fails the report: a summary of the pages that were
# read would say nothing about the one that was not.
ln -s nowhere "$repo/docs/0-broken.md"
commit 'A page that cannot be read' >/dev/null
run
[[ "$rc" -ne 0 ]] || fail "the report exits 0 when a page cannot be read"
listed "error: a page could not be read" || fail "an unreadable page is not named as the reason"
listed "of 0 diagrams" && fail "an unreadable page still prints a summary"

# --- the review of #682: quotes that end, settings, and case -----------------
repo="$work/round"
git init -q -b main "$repo"
mkdir -p "$repo/src" "$repo/docs"
for name in one two three four five six seven eight nine ten; do echo one >"$repo/src/$name.sh"; done
base="$(commit 'Sources as drawn')"
# shellcheck disable=SC2016
{
  # A quote, and a fence opened in it, end at the first line outside the quote.
  printf '> ```mermaid\n> flowchart LR\n\nProse.\n\n```mermaid\nflowchart LR\n```\n\n'
  printf '*Baseline: `%s`, `src/one.sh`.*\n\n' "$base"
  printf '<IMG SRC="flow.SVG">\n\n*Baseline: `%s`, `src/two.sh`.*\n' "$base"
  # A caption ends where the next diagram starts, even without a blank line.
  printf '<img src="flow.svg">\n\n*Baseline: `%s`, `src/three.sh`.*\n' "$base"
  printf '![Next][Flow]\n\n*Baseline: `%s`, `src/four.sh`.*\n' "$base"
  printf '![Inline](flow.svg)\n\n*Baseline: `%s`, `src/ten.sh`.*\n\n' "$base"
  printf '![flow][]\n\n*Baseline: `%s`, `src/five.sh`.*\n\n' "$base"
  printf '![Spaced][spaced]\n\n*Baseline: `%s`, `src/six.sh`.*\n\n' "$base"
  printf '![Upper][upper]\n\n*Baseline: `%s`, `src/eight.sh`.*\n\n' "$base"
  printf '![photo][]\n\n*Baseline: `%s`, `src/nine.sh`.*\n\n' "$base"
  printf '[FLOW]: flow.svg\n[spaced]: <a flow.svg>\n[upper]: flow.SVG\n[photo]: photo.png\n'
} >"$repo/docs/round.md"
# shellcheck disable=SC2016
printf '![Elsewhere][flow]\n\n*Baseline: `%s`, `src/seven.sh`.*\n' "$base" >"$repo/docs/zz-other.md"
touch "$repo/docs/flow.svg" "$repo/docs/a flow.svg"
commit 'Diagrams the review found' >/dev/null
for name in one two three four five six seven eight nine ten; do echo two >"$repo/src/$name.sh"; done
commit 'Change sources' >/dev/null

expect_round() {
  [[ "$rc" -eq 0 ]] || fail "the report exited $rc $1"
  listed "docs/round.md:1: no caption follows it, or its fence is never closed" || fail "a fence left open where its quote ends is not closed there $1"
  listed "docs/round.md:6: baseline $base" || fail "a diagram after a quote that ended is swallowed $1"
  listed "docs/round.md:12: baseline $base" || fail "an upper-case HTML img of an SVG is not seen $1"
  listed "docs/round.md:15: baseline $base" || fail "a diagram right after a caption is swallowed by it $1"
  listed "docs/round.md:18: baseline $base" || fail "a reference-style label is matched by case $1"
  listed "docs/round.md:21: baseline $base" || fail "a caption swallows the inline SVG image after it $1"
  listed "docs/round.md:25: baseline $base" || fail "a collapsed reference-style image is not seen $1"
  listed "docs/round.md:29: baseline $base" || fail "a definition in angle brackets is not read $1"
  listed "docs/round.md:33: baseline $base" || fail "a definition of an upper-case .SVG is not read $1"
  listed "docs/round.md:37:" && fail "a collapsed reference-style image that is not an SVG is read as a diagram $1"
  listed "docs/zz-other.md" && fail "a definition on one page is read on another $1"
  listed "8 of 9 diagrams cite a path changed since their baseline; 1 cannot be checked" || fail "the round summary miscounts $1"
}
run
expect_round ""
# The caller's pathspec settings do not change which pages are read, or how a
# cited path is matched.
for setting in GIT_LITERAL_PATHSPECS GIT_GLOB_PATHSPECS GIT_NOGLOB_PATHSPECS GIT_ICASE_PATHSPECS; do
  rc=0
  (cd "$repo" && env "$setting=1" bash "$REPORT") >"$work/out" 2>&1 || rc=$?
  expect_round "under $setting=1"
done

# The caption reader's own page list, which the knowledge test reads without
# the report's settings, does not depend on them either.
# shellcheck source=bin/lib/diagram-captions.sh
source "$SCRIPT_DIR/../bin/lib/diagram-captions.sh"
plain="$(cd "$repo" && diagram_pages)"
[[ "$plain" == *docs/round.md* ]] || fail "the page list misses a page in docs/"
for setting in GIT_LITERAL_PATHSPECS GIT_GLOB_PATHSPECS GIT_NOGLOB_PATHSPECS GIT_ICASE_PATHSPECS; do
  [[ "$(cd "$repo" && env "$setting=1" bash -c 'source "$1" && diagram_pages' _ "$SCRIPT_DIR/../bin/lib/diagram-captions.sh")" == "$plain" ]] ||
    fail "the page list changes under $setting=1"
done

# A tracked page that is now a directory cannot be read as a page.
rm "$repo/docs/zz-other.md"
mkdir "$repo/docs/zz-other.md"
run
[[ "$rc" -ne 0 ]] || fail "the report exits 0 when a page is a directory"
listed "error: a page could not be read" || fail "a page that is a directory is not named as the reason"

# A page whose name holds a tab would split the reader's tab-separated rows, so
# its links would resolve from the wrong directory. It is refused instead.
rm -rf "$repo/docs/zz-other.md"
g checkout -q -- docs
mkdir -p "$repo/docs/a	b"
# shellcheck disable=SC2016
printf '![T](t.svg)\n\n*Baseline: `%s`, [one](../../src/one.sh).*\n' "$base" >"$repo/docs/a	b/page.md"
commit 'A page with a tab in its path' >/dev/null
run
[[ "$rc" -ne 0 ]] || fail "the report exits 0 on a page with a tab in its path"
listed "error: a page could not be read" || fail "a page with a tab in its path is not named as the reason"

# --- a source that does not exist (#684) ------------------------------------
repo="$work/missing"
git init -q -b main "$repo"
mkdir -p "$repo/src" "$repo/lib" "$repo/docs"
for name in kept changed gone old; do echo one >"$repo/src/$name.sh"; done
echo one >"$repo/lib/stable.sh"
commit 'Sources' >/dev/null
g rm -q src/old.sh
# Two submodules, as gitlinks: their commits are not in this repository.
mkdir "$repo/sub" "$repo/sub2"
g update-index --add --cacheinfo "160000,$(printf '1%.0s' {1..40}),sub"
g update-index --add --cacheinfo "160000,$(printf '2%.0s' {1..40}),sub2"
base="$(commit 'Remove a source before the baseline')"
# shellcheck disable=SC2016
{
  printf '![A](a.svg)\n\n*Baseline: `%s`, [typo](../src/kpet.sh).*\n\n' "$base"
  printf '![B](a.svg)\n\n*Baseline: `%s`, [kept](../src/kept.sh "Kept").*\n\n' "$base"
  printf '![C](a.svg)\n\n*Baseline: `%s`, `src/old.sh`.*\n\n' "$base"
  printf '![D](a.svg)\n\n*Baseline: `%s`, `src/changed.sh`, `src/kpet.sh`.*\n\n' "$base"
  printf '![E](a.svg)\n\n*Baseline: `%s`, `src/gone.sh`.*\n\n' "$base"
  printf '![F](a.svg)\n\n*Baseline: `%s`, `src/new.sh`.*\n\n' "$base"
  printf '![G](a.svg)\n\n*Baseline: `%s`, `lib/`, [kept](../src/kept.sh).*\n\n' "$base"
  printf '![H](a.svg)\n\n*Baseline: `%s`, [root](../).*\n\n' "$base"
  printf '![M](a.svg)\n\n*Baseline: `%s`, [sub](../sub).*\n\n' "$base"
  printf '![N](a.svg)\n\n*Baseline: `%s`, [sub2](../sub2).*\n\n' "$base"
  # A trailing slash does not hide a change: git diff matches no file by it (#688).
  printf '![O](a.svg)\n\n*Baseline: `%s`, `src/changed.sh/`.*\n\n' "$base"
  printf '![P](a.svg)\n\n*Baseline: `%s`, [sub](../sub/).*\n' "$base"
} >"$repo/docs/missing.md"
touch "$repo/docs/a.svg"
commit 'Diagrams' >/dev/null
echo two >"$repo/src/changed.sh"
echo one >"$repo/src/new.sh"
g rm -q src/gone.sh
g update-index --cacheinfo "160000,$(printf '3%.0s' {1..40}),sub"
commit 'Change, add and remove sources' >/dev/null
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on sources that do not exist"
listed "docs/missing.md:1: its caption cites src/kpet.sh, which is in neither HEAD nor baseline $base" || fail "a mistyped source reads as unchanged"
listed "docs/missing.md:5: its caption cites src/kept.sh \"Kept\", which is in neither HEAD nor baseline $base" || fail "a link with a title reads as unchanged"
listed "docs/missing.md:9: its caption cites src/old.sh, which is in neither HEAD nor baseline $base" || fail "a source removed before the baseline reads as unchanged"
listed "docs/missing.md:13: its caption cites src/kpet.sh, which" || fail "a missing source beside a changed one is not named"
listed "docs/missing.md:13: baseline" && fail "a diagram with a missing source is counted as changed"
listed "docs/missing.md:17: baseline $base" || fail "a source removed since the baseline is not a change"
listed "docs/missing.md:21: baseline $base" || fail "a source added since the baseline is not a change"
listed "docs/missing.md:25:" && fail "an unchanged directory source is listed"
listed "docs/missing.md:29: baseline $base" || fail "a diagram citing the repository root is not a change"
listed "docs/missing.md:33: baseline $base" || fail "a submodule whose commit moved is not a change"
listed "docs/missing.md:37:" && fail "an unchanged submodule is listed, or read as missing"
listed "docs/missing.md:41: baseline $base" || fail "a changed file cited with a trailing slash reads as unchanged"
listed "docs/missing.md:45: baseline $base" || fail "a submodule cited with a trailing slash is not a change"
listed "6 of 12 diagrams cite a path changed since their baseline; 4 cannot be checked" || fail "the missing-source summary miscounts"

# --- definitions are read first, and shortcut images are seen (#686) ---------
# A reference image is a diagram only when a definition of its label, anywhere
# on the page, names an SVG. Any other image takes no caption and hides no line.
repo="$work/defs"
git init -q -b main "$repo"
mkdir -p "$repo/src" "$repo/docs"
for name in one two three four five six seven eight nine ten; do echo one >"$repo/src/$name.sh"; done
base="$(commit 'Sources as drawn')"
# A shortcut image, defined before it in another case or after it in brackets.
# shellcheck disable=SC2016
{
  printf '[early]: flow.svg\n\n![Early]\n\n*Baseline: `%s`, `src/one.sh`.*\n\n' "$base"
  printf '![late]\n\n*Baseline: `%s`, `src/two.sh`.*\n\n[late]: <a flow.svg>\n' "$base"
} >"$repo/docs/shortcut.md"
# A caption keeps the sources on its later lines when a line holds an image
# that is not a diagram, whatever the lines before it end with.
# shellcheck disable=SC2016
{
  printf '![D](flow.svg)\n\n*Baseline: `%s`. It is **bold**\n' "$base"
  printf '%s\n' 'and escaped \*' 'and 2 *' '![x] in prose, then' 'a line holding ![y] and `![z]`, then `src/three.sh`.*' ''
  printf '![E](flow.svg)\n\n*Baseline: `%s`.\nA photo, ![p][photo], then `src/four.sh`.*\n\n[photo]: photo.png\n' "$base"
} >"$repo/docs/wrap.md"
# An image that is not a diagram, with an italic line and the definitions
# directly under it, hides neither the definitions nor the diagram after them.
n=0
for form in '![photo]' '![nothing]' '![Photo][photo]' '![photo][]'; do
  n=$((n + 1))
  # shellcheck disable=SC2016
  {
    printf '%s\n*A photo of the team.*\n[photo]: photo.png\n[flow]: flow.svg\n\n' "$form"
    printf '![The flow][flow]\n\n*Baseline: `%s`, `src/five.sh`.*\n' "$base"
  } >"$repo/docs/hide-$n.md"
done
# An inline image is not a shortcut, a reference image of an SVG is seen
# whatever stands before it on its line, and a definition inside a code block
# is not one.
# shellcheck disable=SC2016
{
  printf '![flow](x.png)\n\n*Baseline: `%s`, `src/six.sh`.*\n\n' "$base"
  printf '![A][flow] and ![photo]\n\n*Baseline: `%s`, `src/seven.sh`.*\n\n' "$base"
  printf '![boxed]\n\n*Baseline: `%s`, `src/eight.sh`.*\n\n' "$base"
  printf 'Compare ![old] and ![logo][photo] with ![B][flow]\n\n*Baseline: `%s`, `src/nine.sh`.*\n\n' "$base"
  printf '[flow]: a.svg\n[photo]: photo.png\n\n```markdown\n[boxed]: flow.svg\n```\n'
} >"$repo/docs/first.md"
# A definition that names an SVG counts wherever another of its label sits:
# after it, under the caption, or before it (#696), as a line Markdown does not
# read as a definition: no destination, a code block, the rest of a paragraph,
# words after the destination.
# shellcheck disable=SC2016
printf '[flow]: a.svg\n\n![Twice][flow]\n*Baseline: `%s`, `src/ten.sh`.*\n[flow]: photo.png\n' "$base" >"$repo/docs/twice.md"
n=0
for form in '[flow]:' '    [flow]: photo.png' $'Some text\n[flow]: photo.png' '[flow]: photo.png and more words'; do
  n=$((n + 1))
  # shellcheck disable=SC2016
  printf '# Page\n\n%s\n\n![Later][flow]\n\n*Baseline: `%s`, `src/ten.sh`.*\n\n[flow]: a.svg\n' "$form" "$base" >"$repo/docs/later-$n.md"
done
# That later definition is an SVG in any case of its extension and with a
# fragment or a query after it, and is not one when ".svg" only sits inside
# its file name (#716).
# shellcheck disable=SC2016
printf '[flow]: photo.png\n\n![Upper][flow]\n*Baseline: `%s`, `src/ten.sh`.*\n\n[flow]: a.SVG\n' "$base" >"$repo/docs/upper.md"
# shellcheck disable=SC2016
printf '[flow]: a.svg\n\n![Inside][flow]\n*Baseline: `%s`, `src/ten.sh`.*\n\n[flow]: a.svg.png\n' "$base" >"$repo/docs/inside.md"
n=0
for tail in '#dark' '?raw=true'; do
  n=$((n + 1))
  # shellcheck disable=SC2016
  printf '[flow]: photo.png\n\n![Tail][flow]\n*Baseline: `%s`, `src/ten.sh`.*\n\n[flow]: a.svg%s\n' "$base" "$tail" >"$repo/docs/tail-$n.md"
done
touch "$repo/docs/flow.svg" "$repo/docs/a flow.svg" "$repo/docs/a.svg" "$repo/docs/photo.png"
commit 'Reference images of every kind' >/dev/null
for name in one two three four five six seven eight nine ten; do echo two >"$repo/src/$name.sh"; done
commit 'Change sources' >/dev/null
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on the reference images"
listed "docs/shortcut.md:3: baseline $base" || fail "a shortcut image defined above it is not seen"
listed "docs/shortcut.md:7: baseline $base" || fail "a shortcut image defined below it is not seen"
listed "changed: src/three.sh" || fail "a caption line holding a shortcut image that is not a diagram ends the caption"
listed "docs/wrap.md:9: baseline $base" || fail "a caption line holding a reference image that is not an SVG ends the caption"
for n in 6 7 12; do listed "docs/wrap.md:$n:" && fail "an image in a caption that is not a diagram starts one (line $n)"; done
for n in 1 2 3 4; do
  listed "docs/hide-$n.md:6: baseline $base" || fail "an image that is not a diagram hides the diagram after it (form $n)"
  listed "docs/hide-$n.md:1:" && fail "an image that is not an SVG is read as a diagram (form $n)"
done
listed "docs/first.md:1:" && fail "an inline image is read as a shortcut to a definition of the same name"
listed "docs/first.md:5: baseline $base" || fail "a full reference before a shortcut on one line is not read as the full reference"
listed "docs/first.md:9:" && fail "a definition inside a code block is read as one"
listed "docs/first.md:13: baseline $base" || fail "an image that is not a diagram hides the SVG reference image after it on its line"
listed "docs/twice.md:3: baseline $base" || fail "a later definition that names no SVG hides the diagram"
listed "docs/later-1.md:5: baseline $base" || fail "a first definition with no destination hides the diagram"
listed "docs/later-2.md:5: baseline $base" || fail "an indented line shaped like a definition hides the diagram"
listed "docs/later-3.md:6: baseline $base" || fail "a paragraph line shaped like a definition hides the diagram"
listed "docs/later-4.md:5: baseline $base" || fail "a line with words after its destination hides the diagram"
listed "docs/upper.md:3: baseline $base" || fail "a later definition of an upper-case .SVG does not replace the one before it"
listed "docs/inside.md:3: baseline $base" || fail "a later definition with .svg inside its file name replaces the SVG"
listed "docs/tail-1.md:3: baseline $base" || fail "a later definition of an SVG with a fragment does not replace the one before it"
listed "docs/tail-2.md:3: baseline $base" || fail "a later definition of an SVG with a query does not replace the one before it"
listed "19 of 19 diagrams cite a path changed since their baseline; 0 cannot be checked" || fail "the reference-image summary miscounts"

# --- a link to a Markdown heading compares only that section (#836) ---------
# A caption that links `ops.md#deploy` rests on the Deploy section, not on the
# rest of the file: an edit elsewhere in it does not list the diagram.
repo="$work/sections"
git init -q -b main "$repo"
mkdir -p "$repo/docs" "$repo/src"
# The lines of ops.md a test edits, set before each write_ops.
ops_heading=Deploy ops_deploy='Deploy steps.' ops_nested='Roll back.' ops_after='After the fence.'
ops_other='Other text.' ops_later=''
write_ops() {
  # shellcheck disable=SC2016 # Markdown backticks, not commands
  {
    printf '# Ops\n\nIntro.\n\n## %s\n\n%s\n\n### Rollback\n\n%s\n\n' "$ops_heading" "$ops_deploy" "$ops_nested"
    printf '```sh\n## not a heading\n```\n\n%s\n\n## Other notes\n\n%s\n\n' "$ops_after" "$ops_other"
    printf '## Install: and verify!\n\nSteps.\n\n## Twice\n\nFirst.\n\n## Twice\n\nSecond.\n'
    [[ -z "$ops_later" ]] || printf '\n## Later\n\n%s\n' "$ops_later"
  } >"$repo/docs/ops.md"
}
write_ops
printf '# Still\n\nNever edited.\n' >"$repo/docs/still.md"
echo one >"$repo/src/tool.sh"
base="$(commit 'Sources as drawn')"
# shellcheck disable=SC2016
{
  printf '![A](f.svg)\n\n*Baseline: `%s`, [deploy](ops.md#deploy).*\n\n' "$base"
  printf '![B](f.svg)\n\n*Baseline: `%s`, [other](ops.md#other-notes).*\n\n' "$base"
  printf '![C](f.svg)\n\n*Baseline: `%s`, [deploy](ops.md#deploy) and [the file](ops.md).*\n\n' "$base"
  printf '![D](f.svg)\n\n*Baseline: `%s`, [install](ops.md#install-and-verify).*\n\n' "$base"
  printf '![E](f.svg)\n\n*Baseline: `%s`, [second](ops.md#twice-1).*\n\n' "$base"
  printf '![F](f.svg)\n\n*Baseline: `%s`, [line](../src/tool.sh#L1).*\n\n' "$base"
  printf '![G](f.svg)\n\n*Baseline: `%s`, [gone](ops.md#no-such-heading).*\n\n' "$base"
  printf '![H](f.svg)\n\n*Baseline: `%s`, [still](still.md#nope).*\n\n' "$base"
  printf '![I](f.svg)\n\n*Baseline: `%s`, [later](ops.md#later).*\n\n' "$base"
  printf '![J](f.svg)\n\n*Baseline: `%s`, [deploy](ops.md#Deploy), [again](ops.md#deploy) and `src/tool.sh`.*\n' "$base"
} >"$repo/docs/page.md"
touch "$repo/docs/f.svg"
commit 'Diagrams citing sections' >/dev/null

ops_other='Other text, edited.' ops_later='Added after the baseline.'
write_ops
commit 'Edit outside the Deploy section' >/dev/null
echo two >"$repo/src/tool.sh"
commit 'Edit the tool' >/dev/null
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on section citations"
section_commits() { # <line of the diagram's entry>
  awk -v at="docs/page.md:$1:" 'index($0, at) == 1 { on = 1; next } /^[^ ]/ { on = 0 } on' "$work/out"
}
listed "docs/page.md:1:" && fail "an edit outside a cited section lists the diagram"
listed "docs/page.md:5: baseline $base" || fail "an edit inside a cited section does not list the diagram"
listed "changed: docs/ops.md#other-notes" || fail "the changed section is not named"
listed "docs/page.md:9: baseline $base" || fail "a file cited whole as well as by a section is compared by section only"
listed "docs/page.md:13:" && fail "a heading with punctuation does not match its GitHub anchor"
listed "docs/page.md:17:" && fail "a repeated heading's -1 anchor does not name the second one"
listed "docs/page.md:21: baseline $base" || fail "an anchor on a file that is not Markdown narrows the comparison"
listed "docs/page.md:25: its caption cites docs/ops.md#no-such-heading, a heading that is not in" || fail "a cited heading that is missing is not reported"
listed "docs/page.md:29: its caption cites docs/still.md#nope, a heading that is not in HEAD" ||
  fail "a missing heading in a file unchanged since the baseline is not reported"
listed "docs/page.md:33: its caption cites docs/ops.md#later, a heading that is not in baseline $base" ||
  fail "a heading missing only at the baseline is not reported"
listed "docs/page.md:37: baseline $base" || fail "a section and a whole file cited together: the whole file's change is not listed"
grep -q -x -F -- '  changed: src/tool.sh' "$work/out" || fail "an unchanged section is listed beside a changed file"
section_commits 37 >"$work/section-37"
grep -q -F 'Edit the tool' "$work/section-37" || fail "the commit that changed a file cited whole is not listed"
grep -q -F 'Edit outside the Deploy section' "$work/section-37" && fail "a commit outside a cited section is listed beside a whole file"
listed "4 of 10 diagrams cite a path changed since their baseline; 3 cannot be checked" || fail "the section summary miscounts"

# A change in a subsection, under a deeper heading, is a change to the section;
# a heading inside a code block is not a heading, so it ends nothing.
ops_nested='Roll back, edited.'
write_ops
commit 'Edit the Rollback subsection' >/dev/null
ops_after='After the fence, edited.'
write_ops
commit 'Edit after the fence' >/dev/null
run
listed "docs/page.md:1: baseline $base" || fail "an edit in a subsection does not list the section's diagram"
listed "changed: docs/ops.md#deploy" || fail "the changed section is not named"
section_commits 1 >"$work/section-1"
grep -q -F 'Edit the Rollback subsection' "$work/section-1" || fail "the commit that changed the section is not listed under it"
grep -q -F 'Edit after the fence' "$work/section-1" || fail "a fenced heading ended the section: a later edit in it is not listed"
grep -q -F 'Edit outside the Deploy section' "$work/section-1" && fail "a commit that changed only another section is listed under it"
section_commits 37 >"$work/section-37"
grep -q -F 'Edit the Rollback subsection' "$work/section-37" || fail "a section's commit is not listed beside a whole file's"
grep -q -F 'Edit the tool' "$work/section-37" || fail "a whole file's commit is not listed beside a section's"
grep -q -x -F -- '  changed: src/tool.sh docs/ops.md#Deploy' "$work/out" || fail "an anchor cited in two cases is not one section"

# A renamed heading leaves the section unfound at HEAD: it cannot be checked.
ops_heading=Deploying
write_ops
commit 'Rename the Deploy heading' >/dev/null
run
listed "docs/page.md:1: its caption cites docs/ops.md#deploy, a heading that is not in HEAD" || fail "a renamed cited heading is not reported"

# The section reader itself: fences of either kind and any length, HTML
# comments and blocks, and setext headings, as GitHub reads them.
# shellcheck source=bin/lib/diagram-captions.sh
source "$SCRIPT_DIR/../bin/lib/diagram-captions.sh"
cat >"$work/md" <<'EOF'
# Top

Intro
over two lines

Setext One
==========

````md
```
## not a heading
```
still fenced
````

~~~
## tilde fenced
```sh
## still tilde fenced
~~~

```
## backtick fenced
```sh
## an info string does not close a fence
```

<!-- a comment
## hidden in a comment
-->

<details>
## hidden in html
</details>

## Sub Two ##

Sub body.

Setext One
----------

Repeat.

---

    ## indented code

## C# notes

End.
EOF
section_of() { markdown_section "$1" <"$work/md"; }
for gone in not-a-heading tilde-fenced still-tilde-fenced backtick-fenced an-info-string-does-not-close-a-fence \
  hidden-in-a-comment hidden-in-html indented-code no-such-heading; do
  section_of "$gone" >/dev/null && fail "the section reader finds a heading, #$gone, where GitHub sees none"
done
[[ "$(section_of top)" == $'# Top\n\nIntro\nover two lines' ]] || fail "a setext heading does not end a section, or its text stays in the one before"
grep -q -F "Sub body." <<<"$(section_of setext-one)" || fail "a level-2 heading ends a level-1 setext section"
[[ "$(section_of sub-two)" == $'## Sub Two ##\n\nSub body.' ]] || fail "closing #s are kept in the slug, or a setext heading does not end a section"
[[ "$(section_of setext-one-1 | head -2)" == $'Setext One\n----------' ]] || fail "a repeated setext heading is not numbered"
[[ "$(section_of c-notes)" == $'## C# notes\n\nEnd.' ]] || fail "a # inside a heading's text is read as closing it"
[[ "$(section_of SUB-TWO | head -1)" == '## Sub Two ##' ]] || fail "an anchor is matched in one case only"

# --- the knowledge test fails on a page it cannot read, or a spaced source ----
# The knowledge test reads only its own tree, so it runs here from a copy that
# holds what its caption check needs, in a repository of its own.
kt="$work/knowledge"
mkdir -p "$kt/tests" "$kt/bin/lib" "$kt/docs/knowledge"
cp "$SCRIPT_DIR/knowledge-test.sh" "$kt/tests/"
cp "$SCRIPT_DIR/../bin/lib/diagram-captions.sh" "$kt/bin/lib/"
printf -- '---\nsources:\n  - id: readme\n    resource: https://github.com/fixture/agent-harness/blob/0000000/README.md\n---\n' >"$kt/docs/knowledge/index.md"
git init -q -b main "$kt"
# shellcheck disable=SC2016
printf '# Fixture\n\n![F](docs/f.svg)\n\n*Baseline: `0000000`, [readme](README.md).*\n' >"$kt/README.md"
touch "$kt/docs/f.svg"
ln -s nowhere "$kt/docs/0-broken.md"
git -C "$kt" add -A
rc=0
bash "$kt/tests/knowledge-test.sh" >"$work/out" 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] || fail "the knowledge test passes when a page cannot be read"
listed "knowledge test failed: a page could not be read" || fail "the knowledge test does not say a page could not be read"
git -C "$kt" rm -q --cached docs/0-broken.md && rm "$kt/docs/0-broken.md"
touch "$kt/docs/with space.md"
# shellcheck disable=SC2016
printf '# Fixture\n\n![F](docs/f.svg)\n\n*Baseline: `0000000`, [readme](README.md), `docs/with space.md`.*\n' >"$kt/README.md"
rc=0
bash "$kt/tests/knowledge-test.sh" >"$work/out" 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] || fail "the knowledge test passes a code span with a space that names a path"
listed "README.md:3: the caption cites docs/with space.md in a code span" || fail "the knowledge test does not name the spaced source"
# A shortcut image of an SVG is a diagram to the knowledge test too (#686).
printf '# Fixture\n\n![F]\n\nNo caption.\n\n[f]: docs/f.svg\n' >"$kt/README.md"
rc=0
bash "$kt/tests/knowledge-test.sh" >"$work/out" 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] || fail "the knowledge test passes a shortcut SVG image with no caption"
listed "README.md:3: the diagram has no caption" || fail "the knowledge test does not see a shortcut SVG image"

echo "diagram sources tests: passed"
