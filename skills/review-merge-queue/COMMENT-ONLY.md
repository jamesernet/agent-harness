# The comment-only check

Step 5 of the [skill](SKILL.md) carries a `CLEAN` to a new head without a
review when every commit since it was one the owner asked for and changes
nothing but comments and documentation. This check decides that a commit
qualifies. Post its output, which must be empty, in the comment that carries
the verdict.

It uses `J`, the `CLEAN`'s head (or the head a comment
carried it to), and `N`, the new head. Run it after `git fetch origin` and
`git fetch origin "pull/<n>/head"`, with `shfmt` on the PATH. The whole block
must print nothing:

```sh
git diff --no-renames --summary J N | sed 's/^/not a change of content: /'
t=$(mktemp -d)
git diff --no-renames --name-only -z J N | while IFS= read -r -d '' f; do
  case $f in
    *.md)
      case $f in
        SKILL.md | */SKILL.md | AGENTS.md | */AGENTS.md | CLAUDE.md | */CLAUDE.md | \
        skills/* | */skills/* | rules/* | standards/* | agents/* | docs/standards/* | \
        .claude/* | .agents/* | .codex/*)
          echo "agents act on it: $f" ;;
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

It passes a commit that adds, deletes, renames and re-modes no file, and
changes only these:

- **Markdown that documents.** The files agents act on are left out: skills,
  rules, standards, agent definitions, `AGENTS.md`, `CLAUDE.md` and tool
  directories such as `.claude/`. A wording change there can change what an
  agent does, so it keeps its review. Where a repository keeps such files
  elsewhere, or an instruction file loads one, give it a full review too.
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
