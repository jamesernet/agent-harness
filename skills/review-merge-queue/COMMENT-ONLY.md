# The comment-only check

Step 5 of the [skill](SKILL.md) carries a `CLEAN` to a new head without a
review when every commit since it was one the owner asked for and changes
nothing but comments and documentation. This check decides that a commit
qualifies. Post its output, which must be empty, in the comment that carries
the verdict.

It uses `J`, the `CLEAN`'s head (or the head a comment
carried it to), and `N`, the new head. Run it after `git fetch origin` and
`git fetch origin "pull/<n>/head"`, with `shfmt` on the PATH. Run it with
bash: under dash, `read -d` fails and the loop checks nothing, so its first
line fails any other shell. The whole block must print nothing:

```bash
test -n "${BASH_VERSION-}" || echo "not run by bash"
git diff --no-renames --summary J N | sed 's/^/not a change of content: /'
git diff --no-renames --raw J N |
  awk '$1 ~ /^:(120000|160000)$/ || $2 ~ /^(120000|160000)$/ { print "a link or a submodule: " $0 }'
t=$(mktemp -d)
git diff --no-renames --name-only -z J N | while IFS= read -r -d '' f; do
  case $f in
    *.md)
      case $f in
        SKILL.md | */SKILL.md | AGENTS.md | */AGENTS.md | CLAUDE.md | */CLAUDE.md | \
        skills/* | */skills/* | agents/* | */agents/* | rules/* | */rules/* | \
        standards/* | */standards/* | .* | */.*)
          echo "agents act on it: $f" ;;
        README.md | */README.md | docs/*) ;;
        *) echo "not documentation: $f" ;;
      esac ;;
    *)
      git show "N:$f" >"$t/${f##*/}"
      if test -z "$(shfmt -f "$t/${f##*/}")"; then
        echo "neither shell nor Markdown: $f"
      else
        a=$(git show "J:$f" | shfmt -mn --filename "$f") &&
          b=$(git show "N:$f" | shfmt -mn --filename "$f") &&
          test "$a" = "$b" || echo "not comment-only: $f"
      fi ;;
  esac
done
rm -r "$t"
```

It passes a commit that adds, deletes, renames and re-modes no file, changes
no symlink or submodule, and changes only these:

- **Markdown that documents: a `README.md` anywhere, or a file under
  `docs/`.** Even there, the files agents act on fail: `SKILL.md`,
  `AGENTS.md` and `CLAUDE.md`, and anything under a `skills/`, `agents/`,
  `rules/` or `standards/` directory or a dot-directory such as `.claude/`. A
  wording change in one can change what an agent does, so it keeps its review.
  Any other Markdown fails as well, so a file the check cannot place, such as
  an agent template or a skill's reference, goes to review. What the check
  cannot see is a repository's instructions sending agents to a file under
  `docs/`: give such a file a full review.
- **Shell, by shfmt's own test, whose minified form is unchanged.**
  `shfmt -mn` drops comments and keeps everything else. So a `#` line inside a
  heredoc or a quoted string, which is code or data, fails the check, where a
  test of each line's first character would pass it. shfmt parses a Python
  file with a shebang without complaint, so `shfmt -f`, which names only
  shell, comes first.

The check reads lines, not claims: it cannot tell whether a comment is true.
In December 2026 a narrow re-review of such a commit found a misattributed
figure in a comment. The owner's ask is what stands in for that review: the
owner chose what was fixed.
