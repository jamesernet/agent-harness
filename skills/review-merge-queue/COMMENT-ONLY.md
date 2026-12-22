# The comment-only check

Step 5 of the [skill](SKILL.md) carries a `CLEAN` to a new head without a
review when every commit since it was one the owner asked for and changes
nothing but shell comments and READMEs. This check decides that a commit
qualifies. Post its output, which must be empty, in the comment that carries
the verdict.

It uses `J`, the `CLEAN`'s head (or the head a comment
carried it to), and `N`, the new head. Run it after `git fetch origin` and
`git fetch origin "pull/<n>/head"`, with `shfmt` on the PATH. Run it with
bash: under dash, `read -d` fails and the loop checks nothing, so its first
line fails any other shell. Its second fails a head that was not fetched or
was mistyped, since `git diff` would then report only on stderr. The whole
block must print nothing:

```bash
test -n "${BASH_VERSION-}" || echo "not run by bash"
git rev-parse -q --verify "J^{commit}" >/dev/null &&
  git rev-parse -q --verify "N^{commit}" >/dev/null || echo "a head is not a commit here"
git diff --no-renames --summary J N | sed 's/^/not a change of content: /'
git diff --no-renames --raw J N |
  awk '$1 ~ /^:(120000|160000)$/ || $2 ~ /^(120000|160000)$/ { print "a link or a submodule: " $0 }'
shopt -s nocasematch
t=$(mktemp -d)
git diff --no-renames --name-only -z J N | while IFS= read -r -d '' f; do
  case $f in
    *.md)
      case $f in
        SKILL.md | */SKILL.md | AGENTS.md | */AGENTS.md | CLAUDE.md | */CLAUDE.md | \
        skills/* | */skills/* | agents/* | */agents/* | rules/* | */rules/* | \
        standards/* | */standards/* | .* | */.*)
          echo "agents act on it: $f" ;;
        README.md | */README.md)
          git ls-tree N -- ":(top,literal)$f" | grep -q '^100755' && echo "an executable README: $f" ;;
        *) echo "not a README: $f" ;;
      esac ;;
    *)
      git show "N:$f" >"$t/${f##*/}"
      if test -z "$(shfmt -f "$t/${f##*/}")"; then
        echo "neither shell nor Markdown: $f"
      elif test "$({ git show "J:$f"; cat "$t/${f##*/}"; } |
        LC_ALL=C tr -d '\t\n\040-\176\200-\377' | wc -c)" -ne 0; then
        echo "a control character: $f"
      else
        a=$(git show "J:$f" | shfmt -mn --filename "$f") &&
          b=$(git show "N:$f" | shfmt -mn --filename "$f") &&
          test "$a" = "$b" || echo "not comment-only: $f"
      fi ;;
  esac
done
rm -r "$t"
shopt -u nocasematch
```

It passes a commit that adds, deletes, renames and re-modes no file, changes
no symlink or submodule, and changes only these:

- **A `README.md`, anywhere but where agents act on Markdown.** A README
  under a `skills/`, `agents/`, `rules/` or `standards/` directory or a
  dot-directory such as `.claude/` fails, as do `SKILL.md`, `AGENTS.md` and
  `CLAUDE.md`. Matching ignores case. An executable README fails, since it
  can be run. Every other Markdown file fails, `docs/` included: skills read
  ADRs, architecture notes, knowledge pages and agent configuration there and
  act on them, and no list of such paths stays complete. A wording change in
  one can change what an agent does, so it keeps its review. Some READMEs are
  followed too, such as one holding a procedure a skill points to. They still
  carry: the owner accepted that cost rather than keep a list of them.
- **Shell, by shfmt's own test, whose minified form is unchanged.**
  `shfmt -mn` drops comments and keeps everything else, except that it also
  drops a carriage return before a line end and a NUL byte, in code and in
  heredoc data alike. So a file with any control character but a tab or a
  line feed, on either side, fails before the comparison. A `#` line inside a
  heredoc or a quoted string, which is code or data, fails the check, where a
  test of each line's first character would pass it. shfmt parses a Python
  file with a shebang without complaint, so `shfmt -f`, which names only
  shell, comes first. A comment that code reads still passes: a script that
  prints its own `#` lines as usage text, or a marker comment another script
  matches to recognise a file. The owner accepted that cost rather than
  detect such code.

The check reads lines, not claims: it cannot tell whether a comment is true.
In December 2026 a narrow re-review of such a commit found a misattributed
figure in a comment. The owner's ask is what stands in for that review: the
owner chose what was fixed.
