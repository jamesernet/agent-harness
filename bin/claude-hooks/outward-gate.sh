#!/usr/bin/env bash
set -euo pipefail

# Claude Code PreToolUse hook: an action that leaves the machine needs a grant.
#
# "Never push or open a PR without being asked" was a sentence in the
# guidelines with nothing behind it. ADR-004 (#89) gives it a mechanism: the
# owner's yes is written into the branch's own git config as a grant, and this
# gate asks before any `git push` or `gh` write no grant covers.
#
#   branch.<branch>.llmctxGrant   multi-valued, read from --local config only
#
#     push       push the branch to its own ref, never forced
#     pr:new     open a pull request from this branch
#     pr:N       comment on, edit, review, mark ready or close pull request N
#     issue:N    comment on, edit, label, close or reopen issue N
#     merge:N    merge pull request N; `pr:N` never covers a merge
#
# THIRD TENANT ON THE LADDER. `outwardPolicy` resolves like `irreversiblePolicy`
# (repo-local git config, committed .llmctx.json, global git config, built-in
# `ask`), and `agent-harness explain outwardPolicy` reports which tier answered. An
# action a grant covers runs silently. One that no grant covers gets the
# policy: `ask`, `deny`, or nothing under `off`. `remind` is treated as `ask`.
#
# NO GRANT COUNTS ON A PROTECTED BRANCH (#211). A grant goes when its branch is
# deleted and at no other time. A protected branch is never deleted, so a grant
# written on one would cover every later session in that clone. On a branch
# named in `llmctx.protectedBranches`, every covered action gets the policy
# whatever the branch holds: it asks under `ask`, is refused under `deny`, and
# is silent under `off`. The answer says why and names no grant to write, and
# a refusal says the action has to run from a branch that is not protected or
# be done by the owner. That holds whatever shape the command has: a reason it
# would have been given on another branch (a flag no grant covers, a wrapper,
# a heredoc in front of it) is left out here, since each of those sends the
# reader after a grant. Three answers give their own reason and not this one,
# because the gate cannot tell the branch or the directory at all: a branch
# change in front, a directory change it does not follow, and quoted text that
# reads as a command. None of the three names a grant either. A branch whose
# own name begins `heads/` or `refs/` is treated as no branch, so it holds no
# grant that counts. "Protected" is what it is to branch-gate.sh:
# bin/lib/policy.sh resolves the list for both, `main master` where nothing
# sets it, and `agent-harness explain protectedBranches` reports which tier answered.
# A detached HEAD is no branch at all, and asks as it did before.
#
# WHAT A GRANT COVERS, exactly, because everything else asks:
#
#   git push   with `push`: the refspecs name only this branch's own ref
#              (<branch>, HEAD or @, under any spelling git resolves such as
#              heads/<branch> and refs/heads/<branch>, or one of those onto
#              <branch>), read by lib/target.sh as the branch and Codex gates
#              read a push (#484), and the only flags are -u, -v, -q, -n and their long
#              forms, --progress and --porcelain. With no refspec, git config
#              decides where the push goes, so it is covered only where
#              push.default is unset, `simple`, `current` or `nothing` and no
#              remote carries a push refspec or `mirror`. A forced push is never
#              covered; irreversible-gate.sh has its own opinion of that one.
#   gh pr create                              with `pr:new`, and a `--head`
#              that names this branch if it is given at all.
#   gh pr comment|edit|review|ready|close|reopen|lock|unlock|update-branch N   with `pr:N`.
#   gh pr merge N                             with `merge:N`.
#              With no number gh acts on this branch's own pull request:
#              `pr:new` or any `pr:N` on the branch covers that, and for a
#              merge only a `merge:N` does. The number is read as a number
#              only -- a URL or a branch name asks -- and found with the
#              verb's own flag table, so a number inside `--body` is not it.
#              A command that names its repository (`-R`, `--repo`, `GH_REPO`,
#              `GH_HOST`, `GIT_DIR`) asks: a grant is for this branch's
#              repository and the gate does not resolve which one that names.
#              `--admin` and `--delete-branch` ask: they do more than merge or
#              close pull request N. `gh pr new` is `gh pr create`.
#              A merge of a pull request under a merge hold asks whatever is
#              granted (#428, below).
#   gh issue comment|edit|close|reopen|lock|unlock|pin|unpin N      with `issue:N`, for every number
#              named; the repository rule above applies.
#
# AND WHAT NO GRANT COVERS, so these get the policy whatever is granted:
#
#   gh issue create   It has no number a grant could name.
#   gh pr revert      It opens a new pull request.
#   gh issue delete|transfer|develop   Deletion, moving to another repository,
#              or creating a remote branch exceeds an item grant. Plain
#              `gh issue develop N --list` only reads linked branches.
#   gh api            when it writes: a method other than GET, or a field or
#              an `--input` with no method given, which gh sends as POST. The
#              target is a URL, and the gate does not tie one to a pull
#              request or an issue. A read is not covered at all.
#
# WRITING A GRANT ALWAYS ASKS, under every policy but `off`, `deny` included.
# An agent can run `git config`, so a grant it could write silently would be a
# boundary it can step over; that one prompt is the owner's yes. What counts:
#
#   * a `git config` that names the key, in any letter case, and is not
#     plainly a read or an unset. Removing a grant reduces authority.
#   * `git config --rename-section`, or any start of it git accepts, onto or
#     off a `branch.` section, which moves whatever grants the section holds.
#   * `git branch -m`, `-M`, `-c`, `-C`, `--move` or `--copy` in a repository
#     that holds any grant: the branch's section, grants included, goes with
#     the name.
#   * `git clone -c <key>=…`, which writes the key into the new repository.
#   * an Edit or a Write whose path is a repository's `.git/config`, or a bare
#     repository's `config`. The key can be written without `git config`.
#
# A grant written for a protected branch asks like any other, and the prompt
# says the grant will not count. The branch is the one the key names, in the
# repository the write runs in, which need not be the branch checked out. The
# other four ways above ask as they did and do not say it, and neither does a
# write made from inside a git directory for a branch that only the committed
# list protects.
#
# A MERGE IS READ FOR MERGE HOLDS FIRST (#428). A `merge:N` grant is the
# owner's yes given before any verdict existed, and where a merge asked, the
# prompt showed the command and nothing that stood against it. So before any
# `gh pr merge` the gate reads the pull request's comments, with one
# `gh pr view --json number,url,comments` run where the merge runs and given
# the same pull request and repository, so gh resolves both as it will for the
# merge. It applies the merge-hold rules of review-merge-queue step 1, which
# HOLD_JQ below spells out. If the two disagree, the skill's text decides.
#
#   * A hold that stands asks, whatever is granted, and the answer quotes each
#     hold line with the signature of its comment and the comment's URL. A hold
#     never refuses: under `deny` a granted merge under a hold asks, and one no
#     grant covers is refused as before, with the hold shown.
#   * A read that fails, takes longer than about five seconds or prints what
#     the rules cannot be applied to asks, and the answer says the pull request
#     was not checked. So does a merge whose pull request the gate cannot
#     tell: more than one named, an expansion, a flag it does not know, a
#     directory it cannot place, no number named behind a branch change. And
#     a merge in a command that sets `GH_TOKEN`, `GITHUB_TOKEN`, either
#     enterprise token or `GH_CONFIG_DIR`: it may run as another account than
#     the hook reads with, and which account wrote a comment is half of what
#     the rules trust. These are answers of the gate's own, apart from the
#     error path below.
#   * The five seconds are for the whole command. A merge that comes after
#     they are spent is not read, and is said to be not checked.
#   * `gh pr merge N --disable-auto` merges nothing and is read all the same,
#     so under a hold it asks too.
#   * Under `off` no read is made and nothing is added.
#   * No verdict prose is parsed. A DO-NOT-MERGE is seen only through the
#     `Merge hold:` line its comment carries.
#
# It costs one call to GitHub before each merge, and a merge needs GitHub too,
# so a failed read rarely stops a merge that would have worked.
#
# SO DOES CHANGING THE POLICY: a `git config` that sets or unsets
# `llmctx.outwardPolicy`, or removes or renames the `llmctx` section. The key
# decides whether the gate asks at all, and the reasoning is the same. A
# `git config` that sets or unsets `llmctx.protectedBranches` is judged by the
# same rule: that key decides where a grant counts, and a grant already on a
# branch counts again once the branch leaves the list. The prompt says so.
#
# LOWERING A GUARD ASKS (#401). `llmctx.branchPolicy` and
# `llmctx.irreversiblePolicy` guard other gates, and a session that can run
# `git config` could switch either off for its repository. A `git config` write
# to one asks when it lowers the value in effect for that repository, on off <
# remind < ask < deny, with `remind` counted as `ask` for irreversiblePolicy as
# that gate does. The value in effect is the one the resolver gives, whichever
# tier it comes from, not the repo-local key alone. A write that keeps or raises
# it is silent. What the gate cannot read counts as lowering: an unset, a value
# that is a variable or not one of the four, a flag it does not know
# (`--worktree`, `--type`), more words than a key, a value and a pattern, or a
# value in effect that does not resolve. A write the command sends outside the
# repository (`--global`, `--system`, `--file`, a clone's `-c`) asks as one to
# the policy key does, raised or lowered, since the gate has no value to compare
# it with. Under `outwardPolicy off` a lowering is silent here, as a grant write
# is; under `deny` it asks. The prompt names the guard, the key and value
# written, and says from what to what. outwardPolicy and protectedBranches are
# unchanged: they ask whatever the value. Reading the guards, or naming them in
# text, asks nothing: a read stays a read with `--includes`, `--no-includes`,
# `--default <v>` and `--file <path>`, for every key here. A key that only
# begins with one of these names is another key, and asks nothing.
#
# THE PROFILE IS ONE OF THEM. `llmctx.profile` sets the built-in branchPolicy
# (client: deny, personal: remind), so `git config llmctx.profile personal`, or
# an unset that leaves the committed or built-in `personal`, lowers branchPolicy
# from deny to remind without writing it. A write or unset of the profile is
# judged by the branchPolicy it leads to: it asks when that is lower than the
# one in effect, and the prompt says it lowers branchPolicy from X to Y through
# the profile. A branchPolicy set by any tier wins over the profile, so then
# nothing changes and it is silent. A profile that is not one of the two, a
# variable, or a flag the gate does not read asks.
#
# A write that the command itself sends outside the repository it runs in --
# `--global`, `--system`, `--file`, a clone -- asks even where the policy of
# the session's repository is `off`, and so does any covered command whose
# directory the gate cannot tell (below): whose policy applies is then unknown
# too.
#
# The branch is the one checked out where the STATEMENT runs. That is the
# statement's own `git -C` or `--git-dir`, when it gives exactly one of them
# and the path is absolute or no `cd` is anywhere in the command; else the
# last `cd` in front of it in the same shell; else the session's directory.
# bin/lib/target.sh resolves each of those; it is asked per statement, so
# another statement's `-C`, a later `cd` and a `cd` inside a subshell do not
# lend their branch's grant. The branch is taken by its full ref name, so a
# tag or a remote that shares its name (git then prints `heads/main`) changes
# neither which branch it is nor which key holds its grants.
#
# The branch is read when the hook runs, which is before the command does. A
# statement in front of the covered one that can change the branch leaves it
# unknown, and the covered one asks, whatever is granted: a `git checkout`, a
# `git switch`, a `git symbolic-ref HEAD <ref>` or a `gh pr checkout`, in any
# shell of the command, in any directory, behind any wrapper. In a function
# body or a loop, one anywhere in the command counts. `git checkout main &&
# git push origin HEAD` pushes main, and on the branch it was read from it
# would have been covered. A checkout that only restores a file is not told
# from one that changes the branch, so `git checkout -- <file> && git push`
# asks as well. One that comes after the covered statement changes nothing.
#
# Where the directory is not certain the command asks:
#
#   * two options that say where, or a relative one with a `cd` in the command;
#   * a `cd` the shell may not perform or performs elsewhere: in a pipeline, in
#     the background, after `||`, after `&&` in a chain that then breaks, in a
#     function body, behind `if`, `builtin` or `command`, inside a compound
#     command or a brace group;
#   * `cd -`, `pushd`, `popd`, zsh's `chdir`, a relative `cd` after another;
#   * `cd $VAR` unless the name is set exactly once before it by a plain
#     `VAR=<path>` statement. `export`, `declare`, `read`, `printf -v`, `for`
#     and `+=` all count as setting it. An array element (`D[0]=B`) and a
#     nameref (`declare -n R=D; R=B`) do not, and are a limit;
#   * a covered command in a function body or in a loop, condition or body,
#     where a `cd`, `pushd` or `popd` is anywhere in the command: the body runs
#     where the shell stands by then;
#   * a wrapper flag that changes directory: `env --chdir=`, `sudo -D`,
#     `sudo -i`;
#   * a variable that moves git or gh, set anywhere in the command: `GIT_DIR`,
#     `GIT_WORK_TREE`, `GIT_COMMON_DIR`, `GIT_NAMESPACE`, `GIT_CONFIG_*`,
#     `GIT_EXEC_PATH`, `GIT_PUSH_OPTION_*`, `HOME`, `XDG_CONFIG_HOME`,
#     `CDPATH`, `GH_REPO`, `GH_HOST`. "Set" is a word that begins `NAME=` or
#     `NAME+=` or holds `${NAME:=`, or the bare name in a statement whose
#     first word is `export`, `declare`, `typeset`, `readonly`, `local`,
#     `read`, `printf`, `for` or `select`. Only the first word: `IFS= read -r
#     GIT_DIR`, `while read GIT_DIR`, `builtin read GIT_DIR`, `mapfile`,
#     `getopts` and `GIT_DIR[0]=` are not seen. Those reach git only where the
#     name is already exported or `set -a` is on.
#
# The last of those is looked for among the unquoted words of the whole
# command, so the name inside a quoted title or body is text and does not
# count. A quoted string that is nothing but `NAME=value` is one word and does
# count: `git commit -m 'HOME=x' && git push` asks when it is granted. That
# errs toward asking.
#
# FAILS SAFE, the opposite of the other gates. On a command that may be a
# covered one, anything this cannot read is "not covered by a grant" and gets
# the policy: an unparsed refspec, an argument held in a variable, a flag it
# does not know, a directory it cannot resolve, a config file git cannot parse,
# a grant value outside the vocabulary. Where it cannot resolve the policy
# either -- an invalid value, jq or a library missing, an error of its own --
# it asks. On every other command it prints nothing and costs one jq.
#
# A protected list it cannot resolve protects every branch, so no grant counts
# anywhere in that repository until it resolves. The list is resolved with the
# rest of the policy, as it is for the branch gate: an empty list does this, a
# list with no name in it (a space, a tab), and a `.llmctx.json` the library
# rejects for any key it validates, `branchPolicy` included. The answer names
# the error. The branch gate allows in the same state; this gate gives the
# policy's answer.
#
# So does a command that runs inside a git directory (`cd .git`, `git -C
# <repo>/.git`, a session standing there), unless the repository is bare or
# the directory names its own work tree, as a submodule's does. The work
# tree's `.llmctx.json` is out of reach from in there, and the built-in
# list must not stand in for a committed one. The policy is out of reach the
# same way: an `off` that does not come from repo-local config asks there.
#
# HOW A COMMAND IS READ. Twice, and the two readings must agree:
#
#   * bin/lib/target.sh's statement splitter, the one irreversible-gate.sh
#     uses. It knows nothing about quotes, so it cannot be talked out of seeing
#     a statement by one.
#   * a reader of this hook's own that does know quotes, so that
#     `--body "a; b" 12` is one statement with its arguments in the right
#     places. Quoted text becomes one opaque word, a line continuation is
#     joined, a comment is dropped, and a command inside `$( )` or backticks
#     is a statement of its own.
#
# The second reader stays this hook's own, on purpose (#484). The shared
# splitter gives a statement's words and nothing more, and this gate decides
# from five things only the second reader gives:
#
#   * quoted text kept as one word, so a `;`, a `(` or a number inside a
#     `--body` is not read as a separator or an argument;
#   * what ended each statement (`;`, `&&`, `||`, `|`, `&`), which decides
#     whether a `cd` before a command reaches it;
#   * the `( )`, brace group, function, loop, branch or case arm a statement
#     sits in, which decides how far a `cd` or a branch change before it
#     reaches;
#   * a flag for an unquoted expansion and one for a `<<` whose body is kept,
#     each of which makes a granted command ask;
#   * redirections, comments and `$'…'` read the way the shell reads them.
#
# With the splitter in its place, tests/outward-gate-test.sh fails, most often
# by allowing a command that must ask. Those tests pin this reader. The forms
# table does not: both of its tables pass with either reader.
#
# A covered verb the first reading sees and the second does not means quoted
# text reads as a command, or the second reader lost its place. Either way the
# gate cannot tell, and that is "not covered". The cost is a false ask on text
# such as `-m "see (git push origin main)"`; a heredoc body in one of the
# shapes target.sh lists is dropped before either reading and does not ask.
#
# A heredoc in any other shape keeps its body, and both readings then read the
# body as shell, which it may not be. Every covered command that ends after
# that `<<` asks, granted or not: `git commit -m "$(cat <<'EOF' … )" && git
# push` is the common one, and the push run on its own is covered.
#
# The verb is matched behind the prefixes a shell allows (`sudo`, `env K=V`,
# `K=V`, `command`, `timeout 5`, a leading path), behind `if`/`while`/`until`
# and a `!`, with git's global options before the subcommand, in any letter
# case, with quotes or backslashes inside the word, with `$'…'` inside it where
# that holds plain characters and no `\` escape, across a continued line, with
# a redirection written anywhere, and as any statement of a list, a subshell,
# a brace group or a substitution.
#
# A `git` statement whose subcommand is not written out -- an expansion, a
# `$'\x70'` escape, a glob or a brace in the word, as in `git pus[h]` -- asks:
# it may be any of the commands above. So does a `git config` whose key is not
# written out, unless it is plainly a read. The subcommand is looked for
# directly after `git` only: behind a global option (`git -C . $'\x70ush'`,
# `git -c a=b $cmd`, `git --no-pager $cmd`) the word does not wake the gate
# by itself. The key has limits of its own. Both are named below.
#
# A covered command that is among a statement's unquoted words but is not its
# verb is "cannot tell", and asks whatever is granted: behind a wrapper the
# prefix list does not know (`op run -- git push`, `direnv exec . gh pr
# create`, `mise exec --`, `xargs gh pr merge`), behind a wrapper flag with a
# value (`timeout -k 5 60`, `env -u X`), behind `builtin`, `coproc` or
# `time !`. Run directly, the same command is read and a grant covers it. The
# cost is that `echo git push origin main`, unquoted, asks.
#
# Behind `xargs`, a `git config` that names the grant key or a policy key with
# no value written is "cannot tell" too, not a read: xargs appends what it
# reads from stdin, and that may be the value (#407). So is a `git config`
# behind `xargs` with no key written at all, unless it is plainly a read: the
# key may come from stdin too, as in `echo llmctx.outwardPolicy off | xargs git
# config` (#413). The cost is that `xargs -I{} git config <key>`, which
# appends nothing, asks, and so does any `xargs git config` with no key, such
# as `xargs git config -f <file>`.
#
# WHAT IT DOES NOT CLAIM TO CATCH:
#
#   * A command string handed to another interpreter (`eval`, `bash -c`,
#     `sh -c`, a script, a sourced file, an alias, a shell function defined
#     elsewhere, a `trap`), and the verb itself held in a variable or built by
#     an expansion (`$g push`, `{gh,} pr merge 5`, `g{i,}t push`, zsh's `=git`
#     behind a wrapper the prefix list does not know, as in `noglob =git
#     push`). Judging those means evaluating shell, which this never does.
#   * A `git` subcommand or a `git config` key that is not written out and is
#     not where the paragraph above looks: a subcommand behind any global
#     option (`git -C . $'\x70ush' origin main`), unless some other word in the
#     command wakes the gate; a config command with no word in it that wakes
#     the gate at all (`git config "$key" pr:new`); a config key written with
#     an escape behind a flag that takes a value (`git config -f <file>
#     llmctx.$'outwardP\x6flicy' off`, `--type <t>`), where the flag's value
#     is read as the key. `gh` with its group or verb in a variable asks only
#     when a covered word is also in the statement.
#   * Text the quote-aware reader loses its place in: a `[[ ]]` nested in
#     another through a substitution, a `]]` inside a regex
#     (`[[ $x =~ a]](b|c)# ]] || …`), a `#` straight after an array assignment
#     (`x=(a b)#c; …`). What follows on the line is then read as a comment. A
#     covered command there is missed only when the other reading cannot see
#     its verb either: split by a line continuation (`git \⏎push`) or behind
#     a quoted prefix value.
#   * A `sudo` flag cluster with `i` in it (`sudo -ni`, `sudo -Hi`). `-i` on
#     its own asks.
#   * A verb reached some other way: through a git alias
#     (`git -c alias.x=push x`), or by plumbing that pushes without `git push`
#     (`git send-pack`).
#   * A grant or a policy that arrives without a `git config` write the gate
#     reads: `git init --template=<dir>` or `git clone --template=<dir>`
#     copying a config that holds one, a config value with a newline in it
#     that reads as two values, a `git branch` whose move or copy flag is not
#     written out (`git branch -{m,} old new`, `git branch $flag old new`).
#   * A write to `.git/config` from Bash that does not go through
#     `git config`: `sed -i`, `echo >>`, the editor `git config -e` opens. That
#     is a matcher problem, and this does not attempt it.
#   * The policy or the protected list changed some other way: an Edit or a
#     Write to `.llmctx.json`, to `~/.gitconfig` or to another file git reads
#     its global config from. For the list that means a grant already on a
#     branch counts again, unasked, once the branch is off it.
#   * The branch changed inside the command by something other than the four
#     statements named above: `git rebase <upstream> <branch>`, `git bisect`,
#     `git stash branch`, a script, an alias, a git hook, another process.
#     The gate judges the branch it read before the command ran.
#   * A push by a git command other than `push`, `subtree push` or `lfs push`:
#     `git send-pack`, `git svn dcommit`. And what a push travels over:
#     `GIT_SSH_COMMAND`, a remote's URL, `gh repo set-default`.
#   * Which remote a push goes to. `push` covers this branch's own ref on any
#     remote, and nothing here gates `git remote add` or a `pushurl`.
#   * Config that makes a push carry more than the branch, such as
#     `push.followTags`. docs/operations.md, under Release, says what that
#     means for a release tag that has not been pushed yet.
#   * A merge hold on a merge the gate does not read as `gh pr merge N`: a
#     `gh api` call to a merge endpoint, `gh pr --body x merge 12`, a merge
#     behind a wrapper, in `bash -c` or in quoted text. Those ask or pass as
#     they did. Nor a hold posted after the read, which is one moment before
#     the merge, nor one by an account the rules do not trust. A hold line in
#     a review's body or an inline review comment is not read, and is not a
#     hold: step 1 counts only comments in the pull request's conversation
#     (#448). Nor a merge that runs as another account by a way the gate does
#     not read: `sudo`, `unset GH_TOKEN`, a `gh auth switch` earlier in the
#     command. Those are read as if the account were the hook's.
#   * A verdict's release that does not name the head exactly as its hold
#     does: a short SHA on either side, or a full stop after it, leaves the
#     hold standing, and the merge asks until the owner releases all.
#   * A hold line a reader takes for one and the rules do not, or the other
#     way round. A `DO-NOT-MERGE` hold with no head after it is an ordinary
#     hold, lifted by a release with the same signature. A hold line behind a
#     no-break space or a byte-order mark, in lower case or in bold, is not a
#     hold.
#   * A fence in a block that contains it. The gate reads fence lines as if
#     every one stood at the top level, and knows no other block. A fence
#     line inside an HTML block, such as `<!--` … `-->` or `<pre>`, is read
#     as a fence where GitHub renders HTML. A fence inside a list item ends
#     where the item ends, and the gate reads on to a closing line instead,
#     so an unindented ``` after such an item opens a fence on GitHub and
#     closes one here. Either way the gate's fences can fall out of step
#     with the rendered ones, and a release line inside a rendered fence
#     after them can count.
#   * Time outside the five seconds. `jq` applies the rules after the wait,
#     and is not timed. A long run of spaces with more text after it in its
#     line costs time that grows with the square of the run's length,
#     because trailing whitespace is trimmed by a pattern; a run that ends
#     its line costs almost nothing. One trusted comment holding a run of
#     32,000 spaces took 2.3 to 2.9 seconds in #446's review, and a line of
#     16,000 spaces ending in a backtick took 12.7 seconds on a loaded
#     machine in #480's. `claude/settings.json` sets no timeout for this
#     hook, so Claude Code's own default applies.
#   * Why a read failed, when something in `hold_read` other than gh fails.
#     The call sends its errors to /dev/null, so the hook stays quiet when gh
#     dies of a signal; it still asks, with its general reason. And a `gh`
#     wrapper killed at the time limit can leave a child of its own running.
#   * A `gh` alias, an extension, and every `gh` command not listed above:
#     `gh release`, `gh repo`, `gh workflow run` and the rest
#     write to GitHub and are not judged. Nor is how often a grant is used:
#     `pr:new` reads "open one pull request" and nothing counts them.
#   * A repository named outside the command: a `GH_REPO` already exported in
#     the session's environment.
#   * A substitution inside an unquoted heredoc body that target.sh dropped as
#     data. It runs, and nothing reads it; target.sh names the same limit.
#   * A directory changed with no word `cd`, `pushd`, `popd` or `chdir` among
#     the command's unquoted words: `c=cd; $c B`, `{cd,B}`, zsh's `autocd` (a
#     bare directory name), a `trap 'cd B' …`, a sourced file, a function or
#     an alias defined earlier in the session, `eval`.
#   * A variable that moves git or gh, set in a way the list above does not
#     name: `source ./envfile`, `v=GIT_DIR; export $v=…`, a brace form or an
#     escape in the name. And one outside that list: `PATH`,
#     `GIT_CEILING_DIRECTORIES`, `GH_CONFIG_DIR`, an `unset`.
trap 'finish' EXIT

# Set once the payload is known to mention something this gate may cover, and
# cleared by nothing. From then on every way out of this script either records
# a verdict or asks.
candidate=0
settled=0
finish() {
  if [[ "$candidate" -eq 1 && "$settled" -eq 0 ]]; then
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"outward-gate.sh could not judge a command that may push or write to GitHub (jq or one of its libraries is missing, or it hit an error of its own), so it asks. Approve it if this is what you meant."}}'
  fi
  exit 0
}
silent() {
  settled=1
  exit 0
}
# The same answer shape the other gates give Claude Code.
emit() { # <ask|deny> <reason>
  jq -nc --arg r "$2" --arg d "$1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  settled=1
}

# Could this text spell a covered command at all? Loose on purpose: it only
# decides whether the rest of this script runs. Letters may be separated by the
# quotes, backslashes and line continuations a shell would remove, and the verb
# may be in any case. No pattern substitution: bash 3.2 takes minutes to run one
# over a large command.
nl=$'\n'
# What may sit between two letters of a word and still leave the word: a
# backslash, either quote, the `$` of `$'…'`, and a continued line's newline.
j='[\"'"'\$$nl"']*'
mention_re="p${j}u${j}s${j}h|(^|[^[:alnum:]_.-]|\\\\[ntr])${j}g${j}h${j}([^[:alnum:]_-]|\$)"
# The grant key and the policy key both hold `llmctx`; a section is renamed
# with `rename-section` or any `--ren…`; a branch carries its grants with it.
mention_re="${mention_re}|l${j}l${j}m${j}c${j}t${j}x"
mention_re="${mention_re}|r${j}e${j}n${j}a${j}m${j}e|-${j}-${j}r${j}e${j}n"
mention_re="${mention_re}|b${j}r${j}a${j}n${j}c${j}h"
# A git config behind xargs may take its key from stdin, so it has no word above
# (#413).
mention_re="${mention_re}|x${j}a${j}r${j}g${j}s.*c${j}o${j}n${j}f${j}i${j}g"
# git with a first word that is not written out: an expansion, a glob, a brace.
mention_re="${mention_re}|(^|[^[:alnum:]_.-])g${j}i${j}t${j}[[:space:]]+[^[:space:]]*[\$?*{[]"
mentions() { # <text>
  local hit=1
  shopt -s nocasematch
  if [[ "$1" =~ $mention_re ]]; then hit=0; fi
  shopt -u nocasematch
  return "$hit"
}

input="$(cat)"

# Without jq the payload cannot be read at all, so the whole of it is searched
# for anything this gate might cover.
mentions_anything() { # <payload text>
  mentions "$1" || [[ "$1" == *.[Gg][Ii][Tt]/[Cc][Oo][Nn][Ff][Ii][Gg]* ]]
}

if ! command -v jq >/dev/null 2>&1; then
  if mentions_anything "$input"; then candidate=1; fi
  exit 0
fi

# One jq for the whole payload: this runs before every Bash call.
tool="" cwd="" cmd="" file=""
if ! {
  IFS= read -r -d '' tool && IFS= read -r -d '' cwd &&
    IFS= read -r -d '' cmd && IFS= read -r -d '' file
} < <(jq -j '[.tool_name, .cwd, .tool_input.command,
    (.tool_input.file_path // .tool_input.path // .tool_input.target_notebook)]
    | map(if type == "string" then gsub("\u0000"; "") else "" end)
    | join("\u0000") + "\u0000"' 2>/dev/null <<<"$input"); then
  # Not a payload jq can read. It is not a tool call either, but if it names a
  # covered command the safe answer is still to ask.
  if mentions_anything "$input"; then candidate=1; fi
  exit 0
fi
[[ -n "$cwd" ]] || cwd="."

# The libraries the other gates use, from beside this file when installed and
# from bin/lib in a checkout. Sourced only once a payload may be covered.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
load_libraries() {
  POLICY_LIB="$SCRIPT_DIR/llmctx-policy.sh"
  [[ -f "$POLICY_LIB" ]] || POLICY_LIB="$SCRIPT_DIR/../lib/policy.sh"
  [[ -f "$POLICY_LIB" ]] || return 1
  # shellcheck source=../lib/policy.sh
  source "$POLICY_LIB"
  TARGET_LIB="$SCRIPT_DIR/llmctx-target.sh"
  [[ -f "$TARGET_LIB" ]] || TARGET_LIB="$SCRIPT_DIR/../lib/target.sh"
  [[ -f "$TARGET_LIB" ]] || return 1
  # shellcheck source=../lib/target.sh
  source "$TARGET_LIB"
}

# The tool is re-checked here rather than trusted to the matcher in
# claude/settings.json, as in the other gates. Another runner's name for a
# tool is judged as the Claude tool it stands for, and a name nobody knows
# asks (#698); bin/lib/target.sh says why. Claude Code's own names do not
# load the libraries for it.
case "$tool" in
  Bash | Edit | Write | MultiEdit) ;;
  *)
    # Without its libraries it cannot map the name, so it falls back as it
    # does without jq: a payload that names a covered command asks, and so
    # does a write to a file named like a git config, as an Edit's does below.
    if ! load_libraries; then
      if mentions_anything "$input" || [[ "$file" == *[Cc][Oo][Nn][Ff][Ii][Gg]* ]]; then
        candidate=1
      fi
      exit 0
    fi
    llmctx_target_tool "$tool"
    if [[ "$LLMCTX_TOOL" == unknown ]]; then
      llmctx_target_unknown_tool_reason outward-gate.sh "$tool"
      emit ask "$LLMCTX_TOOL_REASON"
      exit 0
    fi
    tool="$LLMCTX_TOOL"
    ;;
esac
case "$tool" in
  Bash) ;;
  Edit | Write | MultiEdit)
    # A repository's config file holds its grants, and an editor tool can
    # write one without `git config`. An Edit or a Write to that file asks, as
    # a grant write does: under every policy but `off`.
    [[ "$file" == *[Cc][Oo][Nn][Ff][Ii][Gg]* ]] || exit 0
    candidate=1
    load_libraries || exit 0
    [[ "$file" == /* ]] || file="$cwd/$file"
    # `.` and `..` are taken out as text first, the way an editor tool resolves
    # a path: `.git/nonexistent/../config` is `.git/config` to it, and to a
    # lookup on disk it is a path that does not exist.
    IFS=/ read -r -a parts <<<"$file"
    kept=()
    for part in ${parts[@]+"${parts[@]}"}; do
      case "$part" in
        "" | .) ;;
        ..) [[ "${#kept[@]}" -eq 0 ]] || unset "kept[$((${#kept[@]} - 1))]" ;;
        *) kept+=("$part") ;;
      esac
    done
    file=""
    for part in ${kept[@]+"${kept[@]}"}; do file="$file/$part"; done
    # A symlink to the file is the file.
    if [[ -L "$file" ]]; then
      link="$(readlink "$file")"
      [[ "$link" == /* ]] || link="${file%/*}/$link"
      file="$link"
    fi
    file="$(llmctx_target_strip_slashes "$file")"
    config_dir="$(llmctx_target_canonical "$(dirname "$file")")"
    config_repo=""
    # In any case: on a case-insensitive filesystem `.git/CONFIG` is the file.
    shopt -s nocasematch
    if [[ "${file##*/}" == "config" ]]; then
      if [[ "${config_dir##*/}" == ".git" ]]; then
        config_repo="${config_dir%/*}"
        [[ -n "$config_repo" ]] || config_repo="/"
      elif [[ -f "$config_dir/HEAD" && -d "$config_dir/objects" && -d "$config_dir/refs" ]]; then
        config_repo="$config_dir" # a bare repository, or a separate git dir
      fi
    fi
    shopt -u nocasematch
    [[ -n "$config_repo" ]] || silent
    if llmctx_policy_resolve_outward "$config_repo" >/dev/null 2>&1; then
      [[ "$LLMCTX_OUTWARD_POLICY" != "off" ]] || silent
      policy_line="outwardPolicy = $LLMCTX_OUTWARD_POLICY (source: $LLMCTX_OUTWARD_POLICY_SOURCE) in $config_repo"
    else
      policy_line="outwardPolicy could not be resolved in $config_repo, so this asks: $LLMCTX_POLICY_ERROR"
    fi
    emit ask "This changes $file, the git config file that holds this repository's grants (branch.<branch>.llmctxGrant). A grant lets its branch push or write to GitHub without asking again, so a change to this file always asks, as writing a grant through git config does.

$policy_line

If the change is what you meant, approve it."
    exit 0
    ;;
  *) exit 0 ;;
esac

[[ -n "$cmd" ]] || exit 0
mentions "$cmd" || exit 0
candidate=1
load_libraries || exit 0

# ---------------------------------------------------------------- reading

# The reader that knows quotes. One statement per line:
# `<group>\t<flag>\t<end>\t<text>`.
#
#   group  which shell the statement runs in: `0` at the top, `0.3` inside the
#          third `( )`, `$( )` or backtick pair opened. A `cd` moves a statement
#          only when its group is the statement's own or one enclosing it.
#   flag   `u` when the statement holds an unquoted `$` expansion or
#          substitution, whose result the shell splits into words; `h` when it
#          ends after a `<<` somewhere in the text; `f` when it ends after a
#          function definition; `k` when it is inside a compound command or a
#          brace group; `l` when it is a loop's condition or in its body; a
#          closing `-` always.
#   end    what ended it: `;` (or a newline), `&&`, `||`, `|`, `&`, `(`, `)`.
#   text   the words, single-spaced, quotes removed. Inside quotes a character
#          that is not plain ([A-Za-z0-9_./:=@+,%^~-] and `$`) becomes `?`, so a
#          quoted string is one word and a `?` always means "quoted, opaque".
#          An unquoted `?` is written `*`: both are globs. A redirection is
#          left out, operator and target both, so `git push>log` and
#          `>log git push` read as `git push`.
#
# `st` is the stack of what encloses the current character: s '…', e $'…',
# d "…", v `${…}`, and three that hold statements of their own -- P `$( )` or
# `<( )`, B backticks, G a plain `( )`. The last line is `.` when the text was
# read to its end and `!` when it ended inside one of those. No last line at
# all means awk died, and the caller treats both as unreadable. It runs under
# LC_ALL=C: bytes, so text that is not ASCII cannot stop it.
# shellcheck disable=SC2016  # an awk program, not a shell string
READER='
function top() { return st == "" ? "" : substr(st, length(st), 1) }
function push(c) { st = st c; mark[length(st)] = length(buf[lvl]); quoted = 0 }
function pop() { st = substr(st, 1, length(st) - 1) }
# While a redirection target is being read its characters go nowhere.
function add(c) { if (redir[lvl]) { if (c != " ") redir[lvl] = 2 } else buf[lvl] = buf[lvl] c }
function last() { return buf[lvl] == "" ? " " : substr(buf[lvl], length(buf[lvl]), 1) }
function plain(c) { return c ~ /[A-Za-z0-9_.\/:=@+,%^~$-]/ ? c : "?" }
# A character inside ${ }: opaque inside double quotes, itself outside them.
function inv(c, raw) { if (st ~ /d/) inq(c); else add(raw ? c : plain(c)) }
# A redirection operator starts here: `>`, `2>>`, `<<-`, `>&`, `>|`, `&>`. The
# file descriptor in front of it is not a word, the operator is not one either,
# and the word after it is the target. `<(` and `>(` hold a command instead.
function redirect(nofd,    w) {
  w = buf[lvl]
  if (!nofd && !redir[lvl] && match(w, /(^| )[0-9]+$/)) buf[lvl] = substr(w, 1, RSTART - (substr(w, RSTART, 1) == " " ? 0 : 1))
  if (c == "<" && nx == "<" && substr(text, i + 2, 1) != "<") heredoc = 1
  if (nx == "(") { add("$"); unq[lvl] = 1; push("P"); enter(); i++; return }
  while (substr(text, i + 1, 1) ~ /[<>&|]/) i++
  if (substr(text, i + 1, 1) == "-" && substr(text, i - 1, 2) == "<<") i++
  redir[lvl] = 1
}
# A character inside quotes. Past 200 of them the rest of the quoted text is
# one "?": no word the gate reads is that long, and appending a large body a
# character at a time is quadratic.
function inq(c) {
  quoted++
  if (quoted <= 200) add(plain(c)); else if (quoted == 201) add("?")
}
function enter() { lvl++; buf[lvl] = ""; unq[lvl] = 0; redir[lvl] = 0; grp[lvl] = grp[lvl - 1] "." (++groups) }
# An empty quoted string is still a word when it stands alone. Inside a word it
# is nothing: pu""sh is push. It does begin the word, so a `#` straight after
# it is the first character of that word and not a comment (#587): `""#x` is
# `#x` to the shell, and is read as `"#x"` is.
function unquote() {
  if (length(buf[lvl]) == mark[length(st)] && last() == " ") {
    if (nx == "" || nx == sprintf("%c", 10) || index(" \t;|&)<>", nx)) add("?")
    else if (nx == "#") { add("?"); i++ }
  }
  pop()
}
function flush(how,    s, inner, inloop) {
  s = buf[lvl]; buf[lvl] = ""; redir[lvl] = 0
  # Inside if, a loop, a case or a brace group a statement runs only sometimes,
  # or in a subshell when the group is piped. The flag k marks one.
  if (s ~ /^[ \t]*\}/ && compound > 0) compound--
  inner = compound > 0 || s ~ /^[ \t]*[{}! \t]*(then|do|else|elif)([ \t]|$)/
  if (s ~ /^[ \t]*\{/) { compound++; inner = 1 }
  while (sub(/^[ \t]*([{}]|(then|do|else|elif|!)([ \t]+|$))/, "", s)) { }
  gsub(/^[ \t]+|[ \t]+$/, "", s)
  if (s ~ /^function([ \t]|$)/) funcdef = 1
  if (s ~ /^(if|while|until|for|case|select)([ \t]|$)/) compound++
  else if (s ~ /^(fi|done|esac)([ \t]|$)/ && compound > 0) compound--
  # A loop runs its condition and its body again, after whatever the body did.
  if (s ~ /^(while|until|for|select)([ \t]|$)/) loops++
  inloop = loops > 0
  if (s ~ /^done([ \t]|$)/ && loops > 0) loops--
  if (s != "") print grp[lvl] "\t" (unq[lvl] ? "u" : "") (heredoc ? "h" : "") (funcdef ? "f" : "") (inner ? "k" : "") (inloop ? "l" : "") "-\t" how "\t" s
  # `( … ) && cd x`: what the `&&` follows is in another group, so a `:` stands
  # in for it here and the `cd` after it is still seen to be conditional.
  else if (how ~ /^(&&|\|\||\||&)$/) print grp[lvl] "\t-\t" how "\t:"
  unq[lvl] = 0
}
BEGIN { sq = "\047"; lvl = 0; grp[0] = "0"; buf[0] = ""; unq[0] = 0; redir[0] = 0 }
{
  text = $0 "\n"; n = length(text)
  for (i = 1; i <= n; i++) {
    c = substr(text, i, 1); nx = substr(text, i + 1, 1); x = top()
    if (x == "s") { if (c == sq) unquote(); else inq(c); continue }
    if (x == "e") {
      if (c == "\\") { inq("?"); i++ } else if (c == sq) unquote(); else inq(c)
      continue
    }
    if (x == "v") {
      if (c == "}") { inv("}", 1); pop() }
      else if (c == "\\") { inv("?"); i++ }
      else if (c == "\"") push("d")
      else if (c == sq && st !~ /d/) push("s")
      else if (c == "$" && nx == "(") { inv("?"); push("P"); enter(); i++ }
      else if (c == "`") { inv("?"); push("B"); enter() }
      else if (c == "$" && nx == "{") { inv("$"); inv("{", 1); push("v"); i++ }
      else inv(c)
      continue
    }
    if (x == "d") {
      if (c == "\\") { if (nx != "\n") inq("?"); i++ }
      else if (c == "\"") unquote()
      else if (c == "$" && nx == "(") { add("?"); push("P"); enter(); i++ }
      else if (c == "$" && nx == "{") { inq("$"); inq("{"); push("v"); i++ }
      else if (c == "`") { add("?"); push("B"); enter() }
      else inq(c)
      continue
    }
    if (c == "\\") { if (nx != "\n") add(plain(nx)); i++ }
    else if (c == sq) push("s")
    else if (c == "\"") push("d")
    else if (c == "$" && nx == sq) { push("e"); i++ }
    else if (c == "$" && nx == "(") { add("$"); unq[lvl] = 1; push("P"); enter(); i++ }
    else if (c == "$" && nx == "{") { add("${"); unq[lvl] = 1; push("v"); i++ }
    else if (c == "`") {
      if (x == "B") { flush(")"); lvl--; pop() }
      else { add("$"); unq[lvl] = 1; push("B"); enter() }
    }
    else if (c == "<" || c == ">") redirect()
    else if (c == "(") {
      # `name()` opens a function body: a `cd` in one runs when it is called.
      # flush() sees the other spelling, `function name {`.
      if (nx == ")" && buf[lvl] != "") funcdef = 1
      flush("("); push("G"); enter()
    }
    else if (c == ")") { flush(")"); if (x == "P" || x == "G") { lvl--; pop() } }
    else if (c == "\n" || c == ";") flush(";")
    else if (c == "|") { if (nx == "|") { flush("||"); i++ } else { flush("|"); if (nx == "&") i++ } }
    else if (c == "&") {
      if (nx == ">") { i++; c = ">"; nx = substr(text, i + 1, 1); redirect(1) }
      else if (nx == "&") { flush("&&"); i++ }
      else flush("&")
    }
    else if (c == "[" && nx == "[" && last() == " ") { add("[["); cond = 1; i++ }
    else if (c == "]" && nx == "]" && cond) { add("]]"); cond = 0; i++ }
    else if (c == "#" && last() == " " && !redir[lvl] && !cond) i = n - 1
    else if (c == " " || c == "\t") {
      if (redir[lvl] == 2) redir[lvl] = 0
      if (!redir[lvl] && last() != " ") add(" ")
    }
    else if (c == "$") { add("$"); unq[lvl] = 1 }
    else if (c == "?") add("*")
    else add(c)
  }
}
# The last line is always one of these two, so a reader that died part of the
# way through is told apart from one that read to the end.
END {
  lost = st != ""
  while (lvl >= 0) { flush(";"); lvl-- }
  print lost ? "!" : "."
}'

# What a shell allows in front of a verb, from the library the other gates use,
# plus the three keywords whose condition is itself a command and the `!` that
# may follow one. The verb is matched in any case: on a case-insensitive
# filesystem `GIT` runs git. zsh's `=git` is git's path, and runs it.
verb_re="^[[:space:]]*((if|while|until|!)[[:space:]]+)*${LLMCTX_CMD_PREFIX_RE}=?([^[:space:]]*/)?"
git_re="${verb_re}[Gg][Ii][Tt][[:space:]]+"
push_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}push([[:space:]]|\$)"
# The global options a push may sit behind and still be read: the ones that say
# where, and the pager. `-c <k>=<v>` is not one, because it can change what a
# bare push pushes.
push_strict_re="${git_re}(-C[[:space:]]+[^[:space:]]+[[:space:]]+|--(git-dir|work-tree)(=|[[:space:]]+)[^[:space:]]+[[:space:]]+|--no-pager[[:space:]]+|-[pP][[:space:]]+)*push([[:space:]]|\$)"
gh_re="${verb_re}[Gg][Hh]([[:space:]]+|\$)"
# `git subtree push` and `git lfs push` push too, by their own rules.
other_push_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}(subtree|lfs)[[:space:]]+([^[:space:]]+[[:space:]]+)*push([[:space:]]|\$)"
# A subcommand word with an expansion, a glob or a brace in it, behind only the
# global options whose shape is certain: `git --no-pager log "$ref"` must not
# read as one.
opaque_re="${git_re}(-[Cc][[:space:]]+[^[:space:]]+[[:space:]]+|--(git-dir|work-tree)(=|[[:space:]]+)[^[:space:]]+[[:space:]]+|--no-pager[[:space:]]+|-[pP][[:space:]]+)*[^[:space:]]*[\$?*{[][^[:space:]]*([[:space:]]|\$)"
config_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}config([[:space:]]+|\$)"
# The grant key and the section it lives in, in any case: git matches both
# case-insensitively, so `Branch.x.LLMCTXGRANT` is the same key.
grant_key_re='[Ll][Ll][Mm][Cc][Tt][Xx][Gg][Rr][Aa][Nn][Tt]'
branch_section_re='(^|[[:space:]])[Bb][Rr][Aa][Nn][Cc][Hh]\.'
# The branch a grant key names, from what grant_what prints.
grant_branch_re="^[Bb][Rr][Aa][Nn][Cc][Hh]\\.(.+)\\.${grant_key_re}( |\$)"
# The policy key, which decides whether the gate asks at all, and its section.
# The protected list is judged as the same kind of key: it decides where a
# grant counts (#211).
protected_key_re='[Pp][Rr][Oo][Tt][Ee][Cc][Tt][Ee][Dd][Bb][Rr][Aa][Nn][Cc][Hh][Ee][Ss]'
policy_key_re="[Ll][Ll][Mm][Cc][Tt][Xx]\\.([Oo][Uu][Tt][Ww][Aa][Rr][Dd][Pp][Oo][Ll][Ii][Cc][Yy]|$protected_key_re)(\$|[^A-Za-z0-9-])"
# The two keys of the other gates. A write to either asks only when it lowers
# what is in effect (#401), so they are matched apart from the two above, which
# ask whatever the value.
# `profile` is one of them: it sets the built-in branchPolicy. A key that only
# begins with one of these names is another key.
lowering_key_re='[Ll][Ll][Mm][Cc][Tt][Xx]\.(([Bb][Rr][Aa][Nn][Cc][Hh]|[Ii][Rr][Rr][Ee][Vv][Ee][Rr][Ss][Ii][Bb][Ll][Ee])[Pp][Oo][Ll][Ii][Cc][Yy]|[Pp][Rr][Oo][Ff][Ii][Ll][Ee])($|[^A-Za-z0-9-])'
profile_key_re='^[Ll][Ll][Mm][Cc][Tt][Xx]\.[Pp][Rr][Oo][Ff][Ii][Ll][Ee]$'
branch_policy_key_re='^[Ll][Ll][Mm][Cc][Tt][Xx]\.[Bb][Rr][Aa][Nn][Cc][Hh][Pp][Oo][Ll][Ii][Cc][Yy]$'
irrev_policy_key_re='^[Ll][Ll][Mm][Cc][Tt][Xx]\.[Ii][Rr][Rr][Ee][Vv][Ee][Rr][Ss][Ii][Bb][Ll][Ee][Pp][Oo][Ll][Ii][Cc][Yy]$'
llmctx_section_re='(^|[[:space:]])[Ll][Ll][Mm][Cc][Tt][Xx]([[:space:]]|$)'
# A statement that can change which branch is checked out: git or gh as a word
# of it, and after that `checkout`, `switch`, `co` (gh's own short name for
# `pr checkout`), or `symbolic-ref` with a ref to point HEAD at. Loose on
# purpose, so that one behind a wrapper is seen too.
branch_change_re='(^|[[:space:]/=])([Gg][Ii][Tt]|[Gg][Hh])[[:space:]](.*[[:space:]])?(checkout|switch|co|symbolic-ref[[:space:]](.*[[:space:]])?HEAD[[:space:]]+[^[:space:]]+)([[:space:]]|$)'
# git takes any unambiguous start of a long option, so `--rename` and
# `--rename-sec` are `--rename-section`.
rename_op_re='(^|[[:space:]])(--ren[a-z-]*|rename-section)([[:space:]]|$)'
section_op_re='(^|[[:space:]])(--re[nm][a-z-]*|rename-section|remove-section)([[:space:]]|$)'
branch_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}branch([[:space:]]+|\$)"
clone_re="${git_re}${LLMCTX_GIT_GLOBAL_OPTS_RE}clone([[:space:]]+|\$)"
# `git branch -m`, `-M`, `-c`, `-C`, in a cluster or not, and `--move`, `--copy`
# or a start of either.
move_flag_re='(^|[[:space:]])(-[A-Za-z]*[mMcC][A-Za-z]*|--(mo|mov|move|cop|copy))([[:space:]]|$)'

# A word with nothing in it the gate has to guess at.
is_literal() { [[ "$1" =~ ^[A-Za-z0-9_./:=@+,%^~-]+$ ]]; }

# The gh commands the gate covers, and every word that names one of them.
gh_pr_verbs=" create comment edit review ready close merge reopen lock unlock update-branch revert "
gh_issue_verbs=" create comment edit close reopen lock unlock pin unpin delete transfer develop "
gh_words=" api create new comment edit review ready close merge reopen lock unlock update-branch pin unpin revert delete transfer develop "

# Which gh command the words after `gh` spell. Sets GH_KEY -- `pr:merge` and
# the like, empty when it is not a covered command, `?` when the gate cannot
# tell -- GH_VERB_END, how many of the words the verb took, GH_NAMED_REPO, and
# GH_REPO_VALUE, the repository the last such flag named.
#
# Only `-R <repo>` and `--repo <repo>` are read past in front of the verb. Any
# other flag there may or may not take the next word as its value, so the verb
# is no longer certain: `gh pr --body x merge 12` merges.
gh_command() { # <words after gh>
  local words=() n i=0 w group="" verb="" unsure=0
  GH_KEY="" GH_VERB_END=0 GH_NAMED_REPO=0 GH_REPO_VALUE=""
  read -r -a words <<<"$1"
  n=${#words[@]}
  while ((i < n)); do
    w="${words[i]}"
    i=$((i + 1))
    case "$w" in
      -R | --repo)
        GH_NAMED_REPO=1
        GH_REPO_VALUE="${words[i]:-}"
        i=$((i + 1))
        ;;
      --repo=*)
        GH_NAMED_REPO=1
        GH_REPO_VALUE="${w#--repo=}"
        ;;
      -R*)
        GH_NAMED_REPO=1
        GH_REPO_VALUE="${w#-R}"
        ;;
      -*) unsure=1 ;;
      *)
        if [[ -z "$group" ]]; then
          group="$w"
          # `gh api` has no verb: its arguments start here.
          [[ "$group" != "api" ]] || break
        else
          verb="$w"
          break
        fi
        ;;
    esac
  done
  GH_VERB_END="$i"
  [[ "$verb" != "new" ]] || verb="create"
  case "$group" in
    api) GH_KEY="api" ;;
    pr) [[ "$gh_pr_verbs" != *" $verb "* ]] || GH_KEY="pr:$verb" ;;
    issue) [[ "$gh_issue_verbs" != *" $verb "* ]] || GH_KEY="issue:$verb" ;;
  esac
  [[ -z "$group" ]] || is_literal "$group" || unsure=1
  case "$group" in
    pr | issue)
      if [[ -n "$verb" ]] && ! is_literal "$verb"; then
        GH_KEY="?"
        return 0
      fi
      ;;
  esac
  [[ "$unsure" -eq 1 ]] || return 0
  GH_KEY=""
  for ((i = 0; i < n; i++)); do
    if [[ "$gh_words" == *" ${words[i]} "* ]]; then
      GH_KEY="?"
      return 0
    fi
  done
}

# Is the gh statement gh_command just read plainly a read or a call for help?
# This is for the pairing of the two readings only, so it leaves out what the
# real judgement in parse_gh adds (an unquoted expansion, a variable that moves
# gh). A `gh api` whose words it cannot place counts as a read here: in the
# quote-blind reading that is the usual state of a `--jq` filter, and the other
# reading decides.
gh_reads() { # <words after gh>
  gh_arguments "$GH_KEY" "$1" "$GH_VERB_END"
  if [[ -n "$ARG_BAD" ]]; then
    [[ "$GH_KEY" == "api" ]]
    return
  fi
  [[ "$ARG_HELP" -eq 0 ]] || return 0
  if [[ "$GH_KEY" == "issue:develop" ]]; then
    [[ "$ARG_LIST" -eq 1 && "$ARG_WRITE_OPTIONS" -eq 0 && "${#ARG_POS[@]}" -eq 1 ]] || return 1
    # A selector cannot expand into another flag that changes --list back to false.
    is_literal "${ARG_POS[0]}" && [[ "${ARG_POS[0]}" != -* ]]
    return
  fi
  [[ "$GH_KEY" == "api" ]] || return 1
  if [[ "$ARG_METHOD_SET" -eq 1 ]]; then
    [[ "$ARG_METHOD" =~ ^[Gg][Ee][Tt]$ ]]
    return
  fi
  [[ "$ARG_FIELDS" -eq 0 ]]
}

# Is the key of a `git config` statement not written out: an expansion, an
# escape, a glob or a brace in it? Then it may be the grant key or the policy
# key. The key is the first word that is not a flag or a subcommand. A flag's
# value in front of it (`-f <file>`, `--type <t>`) is taken for the key, so a
# key written with an escape behind one is not seen: a limit the header names.
config_key_opaque() { # <words after config>
  local words=() w n=0
  read -r -a words <<<"$1"
  for w in ${words[@]+"${words[@]}"}; do
    n=$((n + 1))
    case "$n:$w" in
      *:-* | 1:set | 1:get | 1:unset | 1:list | 1:edit | 1:rename-section | 1:remove-section) continue ;;
    esac
    [[ "$w" == *[\$?*\[\{]* ]]
    return
  done
  return 1
}

# Is this a `git config` with no key written at all: only flags, a subcommand,
# and the values of the flags that take one? Behind xargs the key may then
# come from stdin. Returns 1 for anything else.
config_key_absent() { # <statement>
  local rest words=() w n=0 skip=0
  [[ "$1" =~ $config_re ]] || return 1
  rest="${1:${#BASH_REMATCH[0]}}"
  read -r -a words <<<"$rest"
  for w in ${words[@]+"${words[@]}"}; do
    if [[ "$skip" -eq 1 ]]; then
      skip=0
      continue
    fi
    n=$((n + 1))
    case "$n:$w" in
      *:--*=*) continue ;;
      # Git takes a unique prefix of a long option, so --typ is --type.
      *:-f | *:-t | *:--fil* | *:--bl* | *:--t* | *:--v* | *:--d* | *:--c*)
        skip=1
        continue
        ;;
      # In a short cluster the first f or t takes the rest of the word as its
      # value (-fout), or the next word when it is the last letter (-zf).
      *:-[!-]*[ft])
        [[ "${w%?}" == *[ft]* ]] || skip=1
        continue
        ;;
      *:-* | 1:set | 1:get | 1:unset | 1:list | 1:edit | 1:rename-section | 1:remove-section) continue ;;
    esac
    return 1
  done
  return 0
}

# Which covered command a statement is, by its verb alone. Used on both
# readings, so it must not depend on arguments being in the right places.
# Sets SIG (empty: not covered).
sig_of() { # <statement>
  local rest
  SIG=""
  # Cheap, and most lines of a long script stop here.
  [[ "$1" == *[Gg][Ii][Tt]* || "$1" == *[Gg][Hh]* ]] || return 0
  if [[ "$1" =~ $push_re ]]; then
    SIG="push"
  elif [[ "$1" =~ $other_push_re ]]; then
    SIG="otherpush"
  elif [[ "$1" =~ $config_re ]]; then
    rest="${1:${#BASH_REMATCH[0]}}"
    # A `git config` that names the grant key, or that renames a section onto
    # or off a branch, which moves whatever grants the section holds. Whether
    # it writes is part of what it is: the two readings must agree on that
    # too, or a read in one could stand in for a write in the other.
    if config_key_opaque "$rest" || [[ "$1" =~ $grant_key_re ]] ||
      { [[ "$1" =~ $rename_op_re ]] && [[ "$1" =~ $branch_section_re ]]; }; then
      SIG="grant"
      parse_grant "$1" "-" loose
      [[ "$SKIP" -eq 0 ]] || SIG="grant:read"
    elif [[ "$1" =~ $policy_key_re || "$1" =~ $lowering_key_re ]] ||
      { [[ "$1" =~ $section_op_re ]] && [[ "$1" =~ $llmctx_section_re ]]; }; then
      # The policy key, or its whole section removed or renamed.
      SIG="policy"
      parse_grant "$1" "-" loose policy
      [[ "$SKIP" -eq 0 ]] || SIG="policy:read"
    fi
  elif [[ "$1" =~ $clone_re ]]; then
    # `git clone -c <key>=<value>` writes the key into the new repository.
    if [[ "$1" =~ $grant_key_re ]]; then
      SIG="grant"
    elif [[ "$1" =~ $policy_key_re || "$1" =~ $lowering_key_re ]]; then
      SIG="policy"
    fi
  elif [[ "$1" =~ $branch_re ]]; then
    # Renaming or copying a branch renames or copies its config section, and
    # the grants in it.
    if [[ "${1:${#BASH_REMATCH[0]}}" =~ $move_flag_re ]]; then SIG="move"; fi
  elif [[ "$1" =~ $gh_re ]]; then
    rest="${1:${#BASH_REMATCH[0]}}"
    gh_command "$rest"
    if [[ -n "$GH_KEY" ]]; then
      SIG="gh:$GH_KEY"
      # A read or a call for help is its own kind, so that a write the other
      # reading sees cannot be paired with it.
      [[ "$GH_KEY" == "?" ]] || ! gh_reads "$rest" || SIG="$SIG:read"
    fi
  elif [[ "$1" =~ $opaque_re ]]; then
    # `git $'\x70ush'`, `git pus[h]`, `git {push,}`: the subcommand is not
    # written out, so it may be any of the ones above.
    SIG="opaque"
  fi
}

# A covered command that is in a statement but is not its verb: behind a
# wrapper the prefix list does not know (`op run --`, `direnv exec .`,
# `xargs`), behind a wrapper flag that takes a value the list does not expect
# (`timeout -k 5 60`), behind `builtin` or `coproc`. The gate cannot tell what
# runs, and that is "not covered". Looked for among the unquoted words of the
# quote-aware reading only, so text inside quotes never counts. Behind `xargs`,
# a grant or policy key with no value written is not taken for a read: xargs
# appends what it reads from stdin, and that may be the value (#407). Nor is a
# `git config` with no key written: the key may come that way too (#413). Sets
# STRAY.
stray_of() { # <statement>
  local words=() n i xargs=0
  STRAY=""
  [[ "$1" == *[Gg][Ii][Tt]* || "$1" == *[Gg][Hh]* ]] || return 0
  read -r -a words <<<"$1"
  n=${#words[@]}
  for ((i = 1; i < n; i++)); do
    [[ ! "${words[i - 1]}" =~ (^|/)xargs$ ]] || xargs=1
    [[ "${words[i]}" =~ (^|/)([Gg][Ii][Tt]|[Gg][Hh])$ ]] || continue
    sig_of "${words[*]:i}"
    # One more word, as xargs would append it, turns this read into a write.
    if [[ "$xargs" -eq 1 && ("$SIG" == "grant:read" || "$SIG" == "policy:read") ]]; then
      sig_of "${words[*]:i} x"
    fi
    # With no key written, xargs may append the key too: read it as if the
    # policy key and a value arrived that way.
    if [[ "$xargs" -eq 1 && -z "$SIG" ]] && config_key_absent "${words[*]:i}"; then
      sig_of "${words[*]:i} llmctx.outwardPolicy x"
    fi
    case "$SIG" in
      "" | *:read) ;;
      *)
        STRAY="${words[i]} ${words[i + 1]:-}"
        SIG=""
        return 0
        ;;
    esac
  done
}

# `2>&1`, `>/dev/null`, `<<EOF`: sets REDIRECT_TARGET to what follows the
# operator inside the same word, empty when the target is the next word. The
# pattern is lib/target.sh's, which reads a push's words with it (#484).
is_redirect() { # <word>
  [[ "$1" =~ $LLMCTX_REDIRECT_RE ]] || return 1
  REDIRECT_TARGET="${BASH_REMATCH[3]}"
}

# ---------------------------------------------------------------- where

# The directory statement <n> of the quote-aware reading runs in. Sets DIR, or
# leaves it empty when the gate cannot tell.
#
# lib/target.sh answers for one command text and takes the first `git -C`
# anywhere in it, then the last `cd`. Asked about the whole command it would
# let `git -C <granted repo> status && git push` push from the session's
# directory on the other repository's grant. So it is asked about the statement
# alone, and then about only the `cd`s and assignments that reach it.
#
# A `cd` is followed only where the shell certainly performs it before the
# statement and in the statement's own shell: written plainly as the first
# word, not in a pipeline or the background, not after `||`, after `&&` only
# when `&&` then joins everything up to the statement, not inside a function
# body, and with a variable only when that variable is assigned once. Any other
# `cd`, `pushd` or `popd` that could reach the statement makes its directory
# unknown, and an unknown directory asks.
# `env --chdir=`, `sudo -D`, `sudo -i`: a wrapper flag that changes directory.
wrapper_cd_re='[[:space:]](--chdir(=[^[:space:]]*)?|-D|-i|--login)[[:space:]]'
dir_of() { # <n>
  local n="$1" k j own reach="" first cds=0 unknown=0 d words=() w places=0 func=0 before text var rest
  DIR="" DIR_WHY=""
  # A variable that moves git or gh, set anywhere in the command: where this
  # runs, and so whose policy applies, is not known.
  if sets_env "$env_names"; then
    DIR_WHY="the command sets $ENV_HIT, so the gate cannot tell which repository this acts on"
    return 0
  fi
  # A wrapper flag that changes directory before the command runs:
  # `env --chdir=`, `sudo -D`, `sudo -i`.
  if [[ " ${b_text[n]} " =~ $wrapper_cd_re ]]; then
    DIR_WHY="a flag in it can change the directory it runs in"
    return 0
  fi
  DIR_WHY="a directory change in this command is one the gate does not follow, so it cannot tell where this runs. Run this command on its own, or give git the directory with -C"
  # A function body runs where it is called and a loop body runs again after
  # whatever it did, so a cd anywhere in the text can move either.
  [[ "${b_flag[n]}" != *[fl]* || "$cmd_has_cd" -eq 0 ]] || return 0
  # More than one option that says where: git obeys the last and target.sh
  # reads the first.
  read -r -a words <<<"${b_text[n]}"
  for w in ${words[@]+"${words[@]}"}; do
    case "$w" in -C | --git-dir | --git-dir=*) places=$((places + 1)) ;; esac
  done
  if [[ "$places" -gt 1 ]]; then
    DIR_WHY="it names more than one directory for git, and the gate cannot tell which one git uses"
    return 0
  fi
  own="$(llmctx_target_from_command "${b_text[n]}")"
  if [[ -n "$own" ]]; then
    d="$own"
    # A relative one is relative to wherever a cd has gone.
    [[ "$d" == /* || "$cmd_has_cd" -eq 0 ]] || return 0
  else
    for ((k = 0; k < n; k++)); do
      case "${b_group[n]}" in "${b_group[k]}" | "${b_group[k]}".*) ;; *) continue ;; esac
      text="${b_text[k]}"
      [[ "$text" =~ ^[^\ ]+ ]] || continue
      first="${BASH_REMATCH[0]}"
      [[ "${b_flag[k]}" != *f* && "$first" != "function" ]] || func=1
      case " $text " in
        *" cd "* | *" pushd "* | *" popd "* | *" chdir "*)
          if [[ "$first" != "cd" || "$text" == "cd" || "$func" -eq 1 || "${b_flag[k]}" == *k* ]]; then
            unknown=1
            continue
          fi
          # What ended the statement before it, in the same shell.
          before=";"
          for ((j = k - 1; j >= 0; j--)); do
            if [[ "${b_group[j]}" == "${b_group[k]}" ]]; then
              before="${b_end[j]}"
              break
            fi
          done
          case "$before:${b_end[k]}" in
            "||":* | "|":* | *:"|" | *:"&") unknown=1 ;;
            "&&":*)
              for ((j = k; j < n; j++)); do
                [[ "${b_group[j]}" == "${b_group[k]}" ]] || continue
                case "${b_end[j]}" in "&&" | "(") ;; *) unknown=1 ;; esac
              done
              ;;
          esac
          # target.sh looks a variable up by its first plain assignment and the
          # shell uses whatever set it last, so the name may be set only once,
          # by anything: NAME=, export, declare, read, printf -v, for.
          if [[ "$text" =~ ^cd\ \$\{?([A-Za-z_][A-Za-z0-9_]*) ]]; then
            var="${BASH_REMATCH[1]}"
            var="[ {]${var}[=+: }]"
            rest=0
            for ((j = 0; j < k; j++)); do
              [[ ! " ${b_text[j]} " =~ $var ]] || rest=$((rest + 1))
            done
            [[ "$rest" -eq 1 ]] || unknown=1
          fi
          cds=$((cds + 1))
          reach="$reach$text$nl"
          ;;
        *)
          case "$first" in
            *=*) [[ "$text" == *" "* ]] || reach="$reach$text$nl" ;;
          esac
          ;;
      esac
    done
    d=""
    if [[ "$cds" -gt 0 ]]; then
      d="$(llmctx_target_from_command "$reach")"
      [[ -n "$d" ]] || unknown=1
      # A relative `cd` after another `cd` is relative to the first.
      [[ "$cds" -eq 1 || "$d" == /* ]] || unknown=1
    fi
    [[ "$unknown" -eq 0 ]] || return 0
    [[ -n "$d" ]] || d="$cwd"
  fi
  [[ "$d" == /* ]] || d="$cwd/$d"
  if [[ ! -d "$d" ]]; then
    DIR_WHY="the directory it names is not one the gate can find"
    return 0
  fi
  DIR="$d"
}

# The repository, branch and grants for a directory. BRANCH is empty on a
# detached HEAD, on an unborn branch and outside a repository; GRANTS is empty
# unless every value read is one of the vocabulary's.
grant_re='^(push|pr:new|(pr|issue|merge):[1-9][0-9]*)$'
load_dir() { # <dir>
  local values v
  ROOT="" BRANCH="" GRANTS="" GRANT_NOTE=""
  ROOT="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || ROOT=""
  # The full name, not --abbrev-ref: beside a tag or a remote named `main`
  # that prints `heads/main`, which is on no list and names another key.
  BRANCH="$(git -C "$1" rev-parse --symbolic-full-name HEAD 2>/dev/null)" || BRANCH=""
  case "$BRANCH" in refs/heads/*) BRANCH="${BRANCH#refs/heads/}" ;; *) BRANCH="" ;; esac
  # A branch whose own name begins heads/ or refs/ is no branch here: git reads
  # the destination `heads/main` as the remote's main, so its "own ref" would
  # be another branch's.
  case "$BRANCH" in heads/* | refs/*) BRANCH="" ;; esac
  [[ -n "$BRANCH" ]] || return 0
  # --local, and no includes: a grant in global or included config is ignored.
  values="$(git -C "$1" config --local --no-includes --get-all "branch.$BRANCH.llmctxGrant" 2>/dev/null)" || return 0
  while IFS= read -r v; do
    if ! [[ "$v" =~ $grant_re ]]; then
      GRANT_NOTE="branch.$BRANCH.llmctxGrant holds \"$v\", which is not a grant, so none of its values are trusted"
      return 0
    fi
  done <<<"$values"
  GRANTS="$values"
}
has_grant() { # <value>
  [[ "$nl$GRANTS$nl" == *"$nl$1$nl"* ]]
}

# Is this a branch no grant counts on (#211)? Protected is what it is to
# branch-gate.sh: a name in llmctx.protectedBranches, as bin/lib/policy.sh
# resolves it. Sets PROTECTED_WHY, which is empty when the branch is not one,
# and PROTECTED_REFUSAL, what a refusal there says in place of "until a grant
# covers it": no grant would.
#
# The list is resolved with the rest of the policy file, and where that fails
# every branch counts as protected. The branch gate reads only the keys that
# decide the branch rule, and allows where those fail (#323); this gate gives
# the policy's answer.
protected_branch() { # <root, empty inside a git directory> <branch>
  local err="this runs inside a git directory, where the gate cannot find the work tree's policy file"
  PROTECTED_WHY=""
  [[ -n "$2" ]] || return 0
  if [[ -n "$1" ]]; then
    err=""
    llmctx_policy_resolve "$1" >/dev/null 2>&1 || err="${LLMCTX_POLICY_ERROR:-unknown error}"
    # The resolver already rejects a list of nothing but spaces (#389); this
    # stays in case the list is ever read another way.
    [[ -n "$err" || -n "${LLMCTX_PROTECTED_BRANCHES//[[:space:]]/}" ]] || err="the list holds no branch name"
  fi
  if [[ -n "$err" ]]; then
    PROTECTED_WHY="the protected branches of ${1:-this repository} could not be resolved ($err), and no grant counts on $2 until they can"
    PROTECTED_REFUSAL="No grant counts until the protected branches resolve, so that has to be mended first, or this be done by the owner."
    return 0
  fi
  llmctx_policy_is_protected "$2" || return 0
  PROTECTED_WHY="$2 is a protected branch (protectedBranches = $LLMCTX_PROTECTED_BRANCHES, source: $LLMCTX_PROTECTED_BRANCHES_SOURCE), and no grant counts on one"
  PROTECTED_REFUSAL="Grants do not count on a protected branch, so this has to run from a branch that is not protected, or be done by the owner."
}

# ---------------------------------------------------------------- judging

# Each judge sets WHY: empty when a grant covers the statement, else the
# reason it is not covered.

# Is this refspec the branch's own ref and nothing else? lib/target.sh reads it
# as git does (#484): the source is this branch, or `HEAD` or `@`, under any
# spelling git resolves (`heads/x`, `refs/heads/x`), and the destination is this
# branch or is not given, which pushes the source under its own name. A forced
# update is never covered. A destination after a colon must be written as the
# branch or `refs/heads/<branch>`: there git resolves `heads/x` to
# `refs/heads/x` only when the remote already has x, and otherwise creates
# `refs/heads/heads/x`, another branch.
own_ref() { # <refspec>
  llmctx_target_refspec "$1"
  [[ "$LLMCTX_REF_FORCE" -eq 0 ]] || return 1
  case "$LLMCTX_REF_KIND" in
    current) return 0 ;;
    branch)
      [[ "$LLMCTX_REF_DST" == "$BRANCH" ]] || return 1
      [[ "$LLMCTX_REF_SRC" == "$BRANCH" || "$LLMCTX_REF_SRC" == HEAD ]] || return 1
      case "$1" in
        *:*) [[ "${1#*:}" == "$BRANCH" || "${1#*:}" == "refs/heads/$BRANCH" ]] ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

judge_push() { # <statement> <flag>
  local st="$1" w refs=0 alone=0 value rc
  WHY=""
  if [[ "$2" == *u* ]]; then
    WHY="an unquoted expansion decides its arguments"
    return 0
  fi
  if ! [[ "$st" =~ $push_strict_re ]]; then
    WHY="it has a git option in front of push that can change what is pushed"
    return 0
  fi
  st="${st:${#BASH_REMATCH[0]}}" # what follows `push`
  if sets_env 'GIT_DIR|GIT_WORK_TREE|GIT_COMMON_DIR|GIT_NAMESPACE|GIT_CONFIG[A-Z0-9_]*|GIT_EXEC_PATH|GIT_PUSH_OPTION[A-Z0-9_]*|HOME|XDG_CONFIG_HOME'; then
    WHY="the command sets $ENV_HIT, which can change the repository, the config or the program a push uses"
    return 0
  fi
  if [[ -z "$BRANCH" ]]; then
    WHY="no branch is checked out there, so no grant can cover it"
    return 0
  fi
  # lib/target.sh reads the words (#484): redirects and a comment are not
  # arguments, and an option's value in the next word is not one either.
  llmctx_target_push_words "$st"
  for w in ${LLMCTX_PUSH_OPTIONS[@]+"${LLMCTX_PUSH_OPTIONS[@]}"}; do
    case "$w" in
      --set-upstream | --verbose | --quiet | --progress | --no-progress | --porcelain | --dry-run) ;;
      -[!-]*)
        if ! [[ "$w" =~ ^-[uvqn]+$ ]]; then
          WHY="the grant \`push\` does not cover the flag $w"
          return 0
        fi
        ;;
      *)
        WHY="the grant \`push\` does not cover the flag $w"
        return 0
        ;;
    esac
  done
  for w in ${LLMCTX_PUSH_REMOTE:+"$LLMCTX_PUSH_REMOTE"} ${LLMCTX_PUSH_REFSPECS[@]+"${LLMCTX_PUSH_REFSPECS[@]}"}; do
    if ! is_literal "$w"; then
      WHY="the gate cannot read the argument $w"
      return 0
    fi
  done
  for w in ${LLMCTX_PUSH_REFSPECS[@]+"${LLMCTX_PUSH_REFSPECS[@]}"}; do
    if ! own_ref "$w"; then
      WHY="$w is not the own ref of $BRANCH"
      return 0
    fi
    refs=$((refs + 1))
    [[ "$w" == *:* ]] || alone=1
  done
  if [[ "$refs" -eq 0 ]]; then
    # No refspec: git config decides what is pushed. git config exits 1 when
    # the key is not set and higher when it could not read the config at all.
    value="$(git -C "$DIR" config --get push.default 2>/dev/null)" && rc=0 || rc=$?
    case "$rc:$value" in
      1:* | 0:simple | 0:current | 0:nothing) ;;
      0:*)
        WHY="push.default=$value can push a ref other than $BRANCH; name the branch"
        return 0
        ;;
      *)
        WHY="git config could not be read there"
        return 0
        ;;
    esac
  fi
  if [[ "$refs" -eq 0 || "$alone" -eq 1 ]]; then
    # A remote's own push refspec decides where a refspec with no destination
    # lands, as it does where no refspec is given: with
    # `remote.origin.push = refs/heads/x:refs/heads/main`, `git push origin x`
    # updates main.
    git -C "$DIR" config --get-regexp '^remote\..*\.(push|mirror)$' >/dev/null 2>&1 && rc=0 || rc=$?
    case "$rc" in
      1) ;;
      0)
        WHY="a remote there has a push refspec or mirror set, which can send this push to another ref; give the destination as well ($BRANCH:$BRANCH)"
        return 0
        ;;
      *)
        WHY="git config could not be read there"
        return 0
        ;;
    esac
  fi
  if ! has_grant push; then
    NEED="push"
    WHY="it needs the grant \`push\` on $BRANCH"
  fi
}

# Does a `git config` statement that names the grant key write it? Sets SKIP
# for a read or an unset: removing a grant reduces authority.
#
# It is a read or an unset only when every flag is one of a short list that
# takes no value, and either one of them is a read or an unset action, or the
# first word is `get`, `list`, `unset` or `remove-section`, or the key is the
# only word. Anything else is a write: `--comment --get <key> <value>` writes,
# with a comment that reads "--get".
#
# With `policy` as the fourth argument the statement names the policy key, and
# there an unset is a change like any other: it can take a `deny` away.
#
# Sets ELSEWHERE when the write goes to a file other than the config of the
# repository the statement runs in: `--global`, `--system`, `--file`, and a
# clone's new repository. This repository's policy has no say over that one.
parse_grant() { # <statement> <flag> [loose] [policy]
  local words=() n i w positional=0 action=0
  SKIP=0 ELSEWHERE=0 WHY="it writes a grant"
  [[ "${4:-}" != "policy" ]] || WHY="it changes outwardPolicy, which decides whether a push or a GitHub write asks at all"
  [[ "${4:-}" != "policy" ]] || ! [[ "$1" =~ $protected_key_re ]] ||
    WHY="it changes which branches are protected, and a grant already on a branch counts again once the branch leaves the list"
  [[ "${4:-}" != "policy" ]] || [[ "$1" =~ $policy_key_re ]] || ! [[ "$1" =~ $lowering_key_re ]] ||
    WHY="it writes branchPolicy or irreversiblePolicy outside this repository's own config, where the gate cannot compare it with the value in effect"
  if ! [[ "$1" =~ $config_re ]]; then
    ELSEWHERE=1
    return 0
  fi
  read -r -a words <<<"${1:${#BASH_REMATCH[0]}}"
  n=${#words[@]}
  for ((i = 0; i < n; i++)); do
    case "${words[i]}" in --global | --system | -f | -f?* | --file | --file=* | --blob | --blob=*) ELSEWHERE=1 ;; esac
  done
  [[ "$2" != *u* ]] || return 0
  for ((i = 0; i < n; i++)); do
    w="${words[i]}"
    if is_redirect "$w"; then
      [[ -n "$REDIRECT_TARGET" ]] || i=$((i + 1))
      continue
    fi
    # An unquoted glob or brace can become any words at all. In the quote-blind
    # reading (`loose`) those characters were as likely quoted, and it is the
    # other reading that decides.
    case "${3:-}:$w" in
      loose:*) ;;
      *'*'* | *'['* | *'{'*) return 0 ;;
    esac
    case "$w" in
      --local | --global | --system | --worktree | --show-origin | --show-scope | --null | -z | --name-only | --all) ;;
      --includes | --no-includes | --default=* | -f?* | --file=* | --blob=*) ;;
      --default | -f | --file | --blob) i=$((i + 1)) ;;
      --get | --get-all | --get-regexp | -l | --list) action=1 ;;
      --unset | --unset-all | --remove-section)
        [[ "${4:-}" != "policy" ]] || return 0
        action=1
        ;;
      -*) return 0 ;;
      *) positional=$((positional + 1)) ;;
    esac
  done
  case "${4:-}:${words[0]:-}" in
    *:get | *:list | :unset | :remove-section) action=1 ;;
    policy:unset | policy:remove-section) return 0 ;;
  esac
  [[ "$positional" -ne 1 ]] || action=1
  [[ "$action" -eq 1 ]] || return 0
  SKIP=1 WHY=""
}

# Does a `git config` write to branchPolicy or irreversiblePolicy lower the
# value in effect in <dir>? Returns 0 when it asks and sets LOWER_WHY to say why,
# 1 when it keeps or raises the value (#401). The scale is off < remind < ask <
# deny, and for irreversiblePolicy `remind` counts as `ask`, as that gate does.
#
# What the gate cannot read counts as lowering: an unset, a flag it does not
# know, a value that is not written out or not one of the four, a value in
# effect that does not resolve. The value is compared with the one in effect for
# the repository, whichever tier gives it, not with the repo-local key alone.
policy_rank() { # <guard> <value>: 0-3, or -1 for anything else
  case "$1:$2" in
    *:off) echo 0 ;;
    irreversiblePolicy:remind | *:ask) echo 2 ;;
    *:remind) echo 1 ;;
    *:deny) echo 3 ;;
    *) echo -1 ;;
  esac
}

# A write to `llmctx.profile` changes the built-in branchPolicy: client is
# deny, personal is remind. It lowers the guard when the branchPolicy that
# results is lower than the one in effect. A branchPolicy set by any tier
# (repo-local, committed, global) wins over the profile, so then it changes
# nothing. Same answers as lowers_guard.
lowers_through_profile() { # <root> <value> <unset 0|1> <unreadable>
  local root="$1" value="$2" file="" now="" source="" new_profile new_default
  LOWER_WHY="it changes the profile, which sets the built-in branchPolicy, and the gate cannot tell whether that lowers it"
  [[ -n "$root" ]] || return 0
  now="$(llmctx_policy_resolve_branch "$root" >/dev/null 2>&1 && printf '%s %s' "$LLMCTX_BRANCH_POLICY" "$LLMCTX_BRANCH_POLICY_SOURCE")" || now=""
  [[ -n "$now" ]] || {
    LOWER_WHY="it changes the profile, and the branchPolicy in effect there cannot be resolved, so the gate cannot tell whether this lowers it"
    return 0
  }
  source="${now#* }" now="${now% *}"
  if [[ -n "$4" ]]; then
    LOWER_WHY="it changes the profile, which sets the built-in branchPolicy (now $now), and the gate cannot read what it sets ($4), so it counts as lowering it"
    return 0
  fi
  if [[ "$3" -eq 1 ]]; then
    # What is left is the committed profile, else the built-in `personal`.
    file="$(llmctx_policy_file "$root")"
    new_profile=""
    [[ ! -f "$file" ]] || new_profile="$(jq -r '.profile // empty' "$file" 2>/dev/null)" || new_profile="?"
    [[ -n "$new_profile" ]] || new_profile="personal"
  else
    new_profile="$2"
  fi
  case "$new_profile" in
    client) new_default="deny" ;;
    personal) new_default="remind" ;;
    *)
      LOWER_WHY="it changes the profile, which is \`$new_profile\` after this and not one the gate knows (personal, client), so it counts as lowering branchPolicy, which is $now there now"
      return 0
      ;;
  esac
  # An explicit branchPolicy wins over the profile's default.
  [[ "$source" == built-in:* ]] || return 1
  if [[ "$(policy_rank branchPolicy "$new_default")" -lt "$(policy_rank branchPolicy "$now")" ]]; then
    LOWER_WHY="it lowers branchPolicy from $now to $new_default through the profile ($new_profile)"
    return 0
  fi
  return 1
}

lowers_guard() { # <statement> <dir>
  local words=() pos=() n i o=0 w guard="" value="" unset=0 unreadable="" root cur="" rank_new rank_cur
  LOWER_WHY=""
  [[ "$1" =~ $config_re ]] || return 0
  read -r -a words <<<"${1:${#BASH_REMATCH[0]}}"
  n=${#words[@]}
  for ((i = 0; i < n; i++)); do
    w="${words[i]}"
    if is_redirect "$w"; then
      [[ -n "$REDIRECT_TARGET" ]] || i=$((i + 1))
      continue
    fi
    w="${w//[\'\"]/}"
    case "$w" in
      --local | --add | --replace-all) ;;
      --unset | --unset-all) unset=1 ;;
      -*) unreadable="a flag it does not read: $w" ;;
      *)
        is_literal "$w" || unreadable="a word that is not written out: $w"
        pos+=("$w")
        ;;
    esac
  done
  case "${pos[0]:-}" in
    set) o=1 ;;
    unset)
      o=1
      unset=1
      ;;
  esac
  if [[ "${pos[o]:-}" =~ $branch_policy_key_re ]]; then
    guard="branchPolicy"
  elif [[ "${pos[o]:-}" =~ $irrev_policy_key_re ]]; then
    guard="irreversiblePolicy"
  elif [[ "${pos[o]:-}" =~ $profile_key_re ]]; then
    guard="profile"
  else
    LOWER_WHY="it writes branchPolicy or irreversiblePolicy under a key the gate cannot read, so it counts as lowering one"
    return 0
  fi
  value="${pos[o + 1]:-}"
  [[ "$unset" -eq 1 || -n "$value" ]] || unreadable="no value"
  [[ $((${#pos[@]} - o)) -le 3 ]] || unreadable="more words than a key, a value and a pattern"
  root="$(git -C "$2" rev-parse --show-toplevel 2>/dev/null)" || root=""
  if [[ "$guard" == "profile" ]]; then
    lowers_through_profile "$root" "$value" "$unset" "$unreadable"
    return
  fi
  if [[ -n "$root" ]]; then
    case "$guard" in
      branchPolicy) cur="$(llmctx_policy_resolve_branch "$root" >/dev/null 2>&1 && printf '%s' "$LLMCTX_BRANCH_POLICY")" || cur="" ;;
      *) cur="$(llmctx_policy_resolve_irreversible "$root" >/dev/null 2>&1 && printf '%s' "$LLMCTX_IRREVERSIBLE_POLICY")" || cur="" ;;
    esac
  fi
  if [[ -z "$cur" ]]; then
    LOWER_WHY="it writes $guard, and the value in effect there cannot be resolved, so the gate cannot tell whether this lowers it"
    return 0
  fi
  if [[ "$unset" -eq 1 ]]; then
    LOWER_WHY="it unsets $guard, which is $cur there now, and what is left may be lower"
    return 0
  fi
  if [[ -n "$unreadable" ]]; then
    LOWER_WHY="it writes $guard, which is $cur there now, and the gate cannot read what it sets ($unreadable), so it counts as lowering it"
    return 0
  fi
  rank_new="$(policy_rank "$guard" "$value")"
  rank_cur="$(policy_rank "$guard" "$cur")"
  if [[ "$rank_new" -lt 0 ]]; then
    LOWER_WHY="it writes $guard, which is $cur there now, and \`$value\` is not a value the gate knows (off, remind, ask, deny), so it counts as lowering it"
    return 0
  fi
  if [[ "$rank_new" -lt "$rank_cur" ]]; then
    LOWER_WHY="it lowers $guard from $cur to $value"
    return 0
  fi
  return 1
}

# The flags a covered gh command takes: VALUE holds the ones that take a value,
# SWITCH the ones that do not. Read from `gh <command> --help`, gh 2.106;
# the additional verbs in #210 were checked against gh 2.107.
#
# This table is what finds the pull request number among the words, so a flag
# in the wrong list would point the gate at the wrong one. A flag in neither
# list is "cannot read", and two are left out on purpose: `--admin` merges past
# the branch's protections, and `-d`/`--delete-branch` deletes the remote
# branch, which is more than merging or closing pull request N. The hold read
# (below) sets HOLD_FLAGS to have a merge's two counted as switches: such a
# merge still asks, and the read needs only to find the pull request it names.
HOLD_FLAGS=0
gh_flags() { # <key>
  case "$1" in
    pr:create)
      VALUE=" -a --assignee --attach -B --base -b --body -F --body-file -H --head -l --label -m --milestone -p --project --recover -r --reviewer -T --template -t --title "
      SWITCH=" -d --draft --dry-run -e --editor -f --fill --fill-first --fill-verbose --no-maintainer-edit -w --web "
      ;;
    pr:comment | issue:comment)
      VALUE=" --attach -b --body -F --body-file "
      SWITCH=" --create-if-none --delete-last --edit-last -e --editor -w --web --yes "
      ;;
    pr:edit)
      VALUE=" --add-assignee --add-label --add-project --add-reviewer --attach -B --base -b --body -F --body-file -m --milestone --remove-assignee --remove-label --remove-project --remove-reviewer -t --title "
      SWITCH=" --remove-milestone "
      ;;
    pr:review)
      VALUE=" -b --body -F --body-file "
      SWITCH=" -a --approve -c --comment -r --request-changes "
      ;;
    pr:ready)
      VALUE=" "
      SWITCH=" --undo "
      ;;
    pr:close)
      VALUE=" -c --comment "
      SWITCH=" "
      ;;
    pr:merge)
      VALUE=" -A --author-email -b --body -F --body-file --match-head-commit -t --subject "
      SWITCH=" --auto --disable-auto -m --merge -r --rebase -s --squash "
      [[ "$HOLD_FLAGS" -eq 0 ]] || SWITCH="$SWITCH--admin -d --delete-branch "
      ;;
    issue:create)
      VALUE=" -a --assignee --attach --blocked-by --blocking -b --body -F --body-file -l --label -m --milestone --parent -p --project --recover -T --template -t --title --type "
      SWITCH=" -e --editor -w --web "
      ;;
    issue:edit)
      VALUE=" --add-assignee --add-blocked-by --add-blocking --add-label --add-project --add-sub-issue --attach -b --body -F --body-file -m --milestone --parent --remove-assignee --remove-blocked-by --remove-blocking --remove-label --remove-project --remove-sub-issue -t --title --type "
      SWITCH=" --remove-milestone --remove-parent --remove-type "
      ;;
    issue:close)
      VALUE=" -c --comment --duplicate-of -r --reason "
      SWITCH=" "
      ;;
    pr:revert)
      VALUE=" -b --body -F --body-file -t --title "
      SWITCH=" -d --draft "
      ;;
    issue:delete)
      VALUE=" "
      SWITCH=" --yes "
      ;;
    issue:develop)
      VALUE=" -b --base --branch-repo -n --name --worktree "
      SWITCH=" -c --checkout -l --list "
      ;;
    pr:lock | issue:lock)
      VALUE=" -r --reason "
      SWITCH=" "
      ;;
    pr:update-branch)
      VALUE=" "
      SWITCH=" --rebase "
      ;;
    pr:reopen | issue:reopen)
      VALUE=" -c --comment "
      SWITCH=" "
      ;;
    api)
      VALUE=" --cache -F --field -H --header --hostname --input -q --jq -X --method -p --preview -f --raw-field -t --template "
      SWITCH=" --allow-escape-sequences -i --include --paginate --silent --slurp --verbose "
      return 0
      ;;
    *)
      VALUE=" "
      SWITCH=" "
      ;;
  esac
  # Every pr and issue command inherits these two.
  VALUE="$VALUE-R --repo "
}

# The words after a gh verb, read with that verb's flags. Sets ARG_POS (the
# words that are not a flag or a flag's value), ARG_HEAD, ARG_HELP, and ARG_BAD
# when a word cannot be placed.
flag_eq_re='^(--[A-Za-z][A-Za-z0-9-]*)='
# Track develop's read switch as flags are consumed, including repeated
# booleans. A list-looking string consumed as a value is not a switch.
gh_develop_switch() { # <flag> [boolean value]
  [[ "$GH_KEY" == "issue:develop" ]] || return 0
  case "$1" in
    -l | --list)
      case "${2-true}" in
        true | True | TRUE | t | T | 1) ARG_LIST=1 ;;
        false | False | FALSE | f | F | 0) ARG_LIST=0 ;;
        *) ARG_BAD="the gate cannot read the boolean value for $1" ;;
      esac
      ;;
    -c | --checkout) ARG_WRITE_OPTIONS=1 ;;
  esac
}

gh_arguments() { # <key> <words after gh> <how many of them the verb took>
  local key="$1" words=() n i="$3" w flag value letters
  ARG_POS=() ARG_HEAD="" ARG_HEAD_SET=0 ARG_HELP=0 ARG_BAD=""
  ARG_METHOD="" ARG_METHOD_SET=0 ARG_FIELDS=0
  ARG_LIST=0 ARG_WRITE_OPTIONS=0
  gh_flags "$key"
  read -r -a words <<<"$2"
  n=${#words[@]}
  while ((i < n)); do
    w="${words[i]}"
    i=$((i + 1))
    if is_redirect "$w"; then
      [[ -n "$REDIRECT_TARGET" ]] || i=$((i + 1))
      continue
    fi
    # Unquoted, so the shell may turn it into several words or none.
    case "$w" in
      *'*'* | *'['* | *'{'*','*'}'* | *'{'*'..'*'}'*)
        ARG_BAD="the gate cannot read the argument $w"
        return 0
        ;;
    esac
    flag="" value=""
    if [[ "$w" == "--help" ]]; then
      ARG_HELP=1
      continue
    elif [[ "$w" =~ $flag_eq_re ]]; then
      flag="${BASH_REMATCH[1]}"
      value="${w:${#flag}+1}"
      if [[ "$SWITCH" == *" $flag "* ]]; then
        gh_develop_switch "$flag" "$value"
        [[ -z "$ARG_BAD" ]] || return 0
        continue
      fi
      if [[ "$VALUE" != *" $flag "* ]]; then
        ARG_BAD="$flag is not a flag a grant covers"
        return 0
      fi
    elif [[ "$w" == --?* ]]; then
      flag="$w"
      if [[ "$SWITCH" == *" $flag "* ]]; then
        gh_develop_switch "$flag"
        [[ -z "$ARG_BAD" ]] || return 0
        continue
      fi
      if [[ "$VALUE" != *" $flag "* || "$i" -ge "$n" ]]; then
        ARG_BAD="$flag is not a flag a grant covers"
        return 0
      fi
      value="${words[i]}"
      i=$((i + 1))
    elif [[ "$w" == -[!-]* ]]; then
      # A cluster: switches, then at most one flag that takes the rest of the
      # word, or the next word, as its value.
      letters="${w:1}"
      while [[ -n "$letters" ]]; do
        flag="-${letters:0:1}"
        letters="${letters:1}"
        if [[ "$SWITCH" == *" $flag "* ]]; then
          gh_develop_switch "$flag"
          [[ -z "$ARG_BAD" ]] || return 0
          flag=""
          continue
        fi
        if [[ "$VALUE" != *" $flag "* ]]; then
          ARG_BAD="$flag is not a flag a grant covers"
          return 0
        fi
        if [[ -n "$letters" ]]; then
          value="$letters"
          letters=""
        elif ((i < n)); then
          value="${words[i]}"
          i=$((i + 1))
        else
          ARG_BAD="the flag $flag has no value"
          return 0
        fi
      done
      [[ -n "$flag" ]] || continue
    elif [[ "$w" == "--" ]]; then
      ARG_BAD="the gate does not read past --"
      return 0
    else
      ARG_POS+=("$w")
      continue
    fi
    case "$key:$flag" in
      issue:develop:-b | issue:develop:--base | issue:develop:--branch-repo | issue:develop:-n | issue:develop:--name | issue:develop:--worktree)
        ARG_WRITE_OPTIONS=1
        ;;
      pr:create:-H | pr:create:--head)
        ARG_HEAD="$value"
        ARG_HEAD_SET=1
        ;;
      api:-X | api:--method)
        ARG_METHOD="$value"
        ARG_METHOD_SET=1
        ;;
      api:-f | api:--raw-field | api:-F | api:--field | api:--input) ARG_FIELDS=1 ;;
      *:-R | *:--repo)
        GH_NAMED_REPO=1
        GH_REPO_VALUE="$value"
        ;;
    esac
  done
}

# What a gh statement is, before where it runs matters. Sets SKIP when it is
# not an outward action after all, and WHY when no grant could cover it
# wherever it runs.
parse_gh() { # <statement> <flag>
  local rest
  SKIP=0 WHY=""
  if ! [[ "$1" =~ $gh_re ]]; then
    WHY="the gate cannot read it"
    return 0
  fi
  rest="${1:${#BASH_REMATCH[0]}}"
  gh_command "$rest"
  if [[ "$GH_KEY" == "?" ]]; then
    WHY="the gate cannot tell which gh command this is"
    return 0
  fi
  gh_arguments "$GH_KEY" "$rest" "$GH_VERB_END"
  if [[ -n "$ARG_BAD" ]]; then
    WHY="$ARG_BAD"
    return 0
  fi
  # --help prints and writes nothing.
  if [[ "$ARG_HELP" -eq 1 ]]; then
    SKIP=1
    return 0
  fi
  # Both readings must agree that the list form creates nothing. Unquoted
  # expansions in any argument can add a later --list=false, even when they
  # occupy a repository flag's value rather than the issue selector.
  if [[ "$GH_KEY" == "issue:develop" && "$2" != *u* ]] && gh_reads "$rest"; then
    # Flag values may expand too, including -R before the group and verb.
    # The quote-aware reader replaces quoted metacharacters with ?, so these
    # patterns refer only to unquoted glob and brace expansions.
    case "$rest" in
      *'*'* | *'['* | *'{'*','*'}'* | *'{'*'..'*'}'*)
        WHY="an unquoted glob or brace expansion can add flags, so the gate cannot treat this as a read"
        return 0
        ;;
    esac
    SKIP=1
    return 0
  fi
  if [[ "$GH_KEY" == "api" ]]; then
    # gh sends GET unless told otherwise, and POST once a field or a body is
    # given; `-X GET` turns the fields into a query string. A read is not this
    # gate's business. An unquoted `$ARGS` could hold `-X POST`, so that is
    # not a read the gate can vouch for.
    # The same goes for a whole word that is an expansion, quoted or not:
    # `"$(echo -XPOST)"` is one word and gh reads it as a flag.
    if [[ "$2" == *u* ]]; then
      WHY="an unquoted expansion decides its arguments; quote the argument and the gate can read it"
    elif [[ " ${ARG_POS[*]+${ARG_POS[*]}}" == *" "[\$?]* ]]; then
      WHY="one of its arguments is an expansion, which could be a method or a field"
    elif [[ "$ARG_METHOD_SET" -eq 1 ]]; then
      [[ ! "$ARG_METHOD" =~ ^[Gg][Ee][Tt]$ ]] || SKIP=1
    elif [[ "$ARG_FIELDS" -eq 0 ]]; then
      SKIP=1
    fi
    [[ "$SKIP" -eq 1 || -n "$WHY" ]] ||
      WHY="a gh api write cannot be tied to a pull request or an issue, so no grant covers it"
    return 0
  fi
  if [[ "$2" == *u* ]]; then
    WHY="an unquoted expansion decides its arguments"
  elif sets_env 'GH_REPO|GH_HOST|GIT_DIR|GIT_WORK_TREE'; then
    WHY="the command sets $ENV_HIT, so the gate cannot tell which repository it writes to"
  elif [[ "$GH_NAMED_REPO" -eq 1 ]]; then
    WHY="it names a repository with -R or --repo, and a grant is for the repository its branch is in; drop the flag if that is the one meant"
  elif [[ "$GH_KEY" == "issue:create" ]]; then
    WHY="opening an issue has no number a grant could name, so it gets the policy"
  elif [[ "$GH_KEY" == "pr:revert" || "$GH_KEY" == "issue:delete" || "$GH_KEY" == "issue:transfer" || "$GH_KEY" == "issue:develop" ]]; then
    case "$GH_KEY" in
      pr:revert) WHY="reverting opens a new pull request; a grant for the original pull request does not cover it" ;;
      issue:delete) WHY="deleting an issue cannot be undone; an item grant does not cover it" ;;
      issue:transfer) WHY="transferring an issue changes its repository and number; an item grant does not cover it" ;;
      issue:develop) WHY="develop creates a remote branch; an issue grant does not cover it" ;;
    esac
  fi
}

# Does a grant on this branch cover the gh statement parse_gh just read?
number_re='^[1-9][0-9]*$'
cover_gh() {
  local kind number
  WHY=""
  if [[ -z "$BRANCH" ]]; then
    WHY="no branch is checked out there, so no grant can cover it"
    return 0
  fi
  case "$GH_KEY" in
    pr:create)
      if [[ "${#ARG_POS[@]}" -gt 0 ]]; then
        WHY="the gate cannot read the argument ${ARG_POS[0]}"
      elif [[ "$ARG_HEAD_SET" -eq 1 && "$ARG_HEAD" != "$BRANCH" && "$ARG_HEAD" != *":$BRANCH" ]]; then
        WHY="--head names $ARG_HEAD, and \`pr:new\` opens a pull request from $BRANCH"
      elif ! has_grant pr:new; then
        NEED="pr:new"
        WHY="it needs the grant \`pr:new\` on $BRANCH"
      fi
      return 0
      ;;
    pr:merge) kind="merge" ;;
    issue:*)
      # An issue is always named, and `gh issue edit` takes several.
      if [[ "${#ARG_POS[@]}" -eq 0 ]]; then
        WHY="it names no issue number"
      fi
      for number in ${ARG_POS[@]+"${ARG_POS[@]}"}; do
        if ! [[ "$number" =~ $number_re ]]; then
          WHY="the gate reads an issue by its number only, and this names $number"
        elif ! has_grant "issue:$number"; then
          NEED="issue:$number"
          WHY="it needs the grant \`issue:$number\` on $BRANCH"
        fi
        [[ -z "$WHY" ]] || break
      done
      return 0
      ;;
    *) kind="pr" ;;
  esac
  case "${#ARG_POS[@]}" in
    0)
      # No number: gh acts on this branch's own pull request. `pr:new` or any
      # `pr:N` on the branch covers that, and for a merge only a `merge:N`.
      if [[ "$kind" == "merge" ]]; then
        [[ "$nl$GRANTS" == *"${nl}merge:"* ]] ||
          WHY="it needs a merge grant for the pull request of $BRANCH. Run the merge with the number of that pull request and the gate names the grant to add"
      elif [[ "$nl$GRANTS" != *"${nl}pr:"* ]]; then
        WHY="it needs the grant \`pr:new\` on $BRANCH, or \`pr:<N>\` for its pull request"
      fi
      # The command to grant it is offered here too, but not for a merge: the
      # grant names the pull request's number, which the gate does not look up,
      # and a placeholder in a command line gets pasted.
      [[ -z "$WHY" || "$kind" == "merge" ]] || NEED="pr:new"
      ;;
    1)
      number="${ARG_POS[0]}"
      if ! [[ "$number" =~ $number_re ]]; then
        WHY="the gate reads a pull request by its number only, and this names $number"
      elif ! has_grant "$kind:$number"; then
        NEED="$kind:$number"
        WHY="it needs the grant \`$kind:$number\` on $BRANCH"
      fi
      ;;
    *) WHY="it names more than one pull request" ;;
  esac
}

# ---------------------------------------------------------------- merge holds

# Which pull request a merge names, in the words `gh pr view` takes: HOLD_SEL
# is a number, a pull request's URL or a branch, empty for the branch's own;
# HOLD_REPO is the repository a flag names, if one does. HOLD_CANT says why
# the gate cannot tell, and then nothing is read. Only words that are written
# out are handed on: an expansion, a quoted word with a space in it, or a URL
# that is not `https://<host>/<owner>/<repository>/pull/<number>` and nothing
# more, is "cannot tell".
#
# It reads the statement itself, with gh_command and gh_arguments, so it runs
# before parse_gh, which then leaves those results as the judging needs them.
hold_url_re='^https://[A-Za-z0-9.-]+/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/pull/[1-9][0-9]*$'
hold_word_re='^[A-Za-z0-9._][A-Za-z0-9._/:-]*$'
hold_repo_re='^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+){1,2}$'
hold_target() { # <statement> <flag>
  local rest
  HOLD_SEL="" HOLD_REPO="" HOLD_CANT=""
  if ! [[ "$1" =~ $gh_re ]]; then
    HOLD_CANT="the gate cannot read the command"
    return 0
  fi
  rest="${1:${#BASH_REMATCH[0]}}"
  gh_command "$rest"
  if [[ "$GH_KEY" != "pr:merge" ]]; then
    HOLD_CANT="the gate cannot read the command"
    return 0
  fi
  HOLD_FLAGS=1
  gh_arguments "$GH_KEY" "$rest" "$GH_VERB_END"
  HOLD_FLAGS=0
  if [[ -n "$ARG_BAD" ]]; then
    HOLD_CANT="$ARG_BAD, so the gate cannot tell which pull request this names"
  elif [[ "$2" == *u* ]]; then
    HOLD_CANT="an unquoted expansion decides its arguments"
  elif [[ "${#ARG_POS[@]}" -gt 1 ]]; then
    HOLD_CANT="it names more than one pull request"
  elif [[ "${#ARG_POS[@]}" -eq 1 && "${ARG_POS[0]}" == *://* ]] && ! [[ "${ARG_POS[0]}" =~ $hold_url_re ]]; then
    HOLD_CANT="the gate reads a pull request's URL only as https://<host>/<owner>/<repository>/pull/<number>"
  elif [[ "${#ARG_POS[@]}" -eq 1 ]] && ! [[ "${ARG_POS[0]}" =~ $hold_word_re ]]; then
    HOLD_CANT="the gate cannot read which pull request ${ARG_POS[0]} names"
  elif [[ "$GH_NAMED_REPO" -eq 1 ]] && ! [[ "$GH_REPO_VALUE" =~ $hold_repo_re ]]; then
    HOLD_CANT="the gate cannot read the repository it names"
  fi
  [[ -z "$HOLD_CANT" ]] || return 0
  HOLD_SEL="${ARG_POS[0]:-}"
  [[ "$GH_NAMED_REPO" -eq 0 ]] || HOLD_REPO="$GH_REPO_VALUE"
}

# The hold rules of review-merge-queue step 1, over what `gh pr view --json
# number,url,comments` prints. If the two ever disagree, the skill's text
# decides and this changes.
#
#   * A hold is a line starting `Merge hold:`, a release one starting `Merge
#     hold released:`. Both count only in a comment by the account gh is signed
#     in as (`viewerDidAuthor`) or by the repository's owner (`authorAssociation`
#     `OWNER`). Who GitHub calls the owner of an organisation's repository is
#     GitHub's to say; step 1 does not settle it, and neither does this.
#   * The line starts the line, with nothing in front of it. A hold line inside
#     a code fence counts like any other, and a release line inside one lifts
#     nothing (#448): a hold too many asks, where a release too many lets a
#     merge through. A fence at the top level is read as CommonMark has it:
#     it opens at a line starting with three or more backticks or tildes,
#     after up to three spaces, and closes at a line of at least as many of
#     the same character and nothing else; one never closed runs to the end
#     of the comment. A fence inside another block is not, as the limits
#     above say. A
#     backtick line with a backtick after its run is inline code, not an
#     opening. Taken as one, it would close at the next real opening and let
#     a release inside that fence count.
#   * A comment's signature is its last line that is not blank, when that line
#     starts `Agent:`. A release lifts the holds of earlier comments with the
#     same signature, and an unsigned one lifts unsigned holds.
#   * A line reading exactly `Merge hold released: all`, in a comment with no
#     `Agent:` line anywhere, lifts every earlier hold.
#   * A hold `DO-NOT-MERGE at <head>` is a verdict's. Only a release line
#     naming the same head lifts it, whoever signs that, or the unsigned `all`.
#     Such a release lifts nothing else. Each release line naming a head lifts
#     one hold at that head, the earliest, so a `CLEAN` carries the line once
#     for each verdict it closes. A comment that carries the hold line for one
#     head more than once is one verdict, and places one hold at that head.
#
# The skill has that release line carried by a `CLEAN` that marks each finding
# answered. Whether a comment is one is prose, and the gate parses no verdict
# prose (#428, decision 2): the line is enough here.
#
# Prints the pull request's URL, then a line for each standing hold: the line
# itself, the signature of its comment, and the comment's URL. An answer with
# no URL line at all was not read, whatever gh's exit status says.
HOLD_JQ='
def tidy: sub("[ \t\r]+$"; "");
def after($p): ltrimstr($p) | sub("^[ \t]+"; "");
def head_of: if test("^DO-NOT-MERGE at [^ \t]") then capture("^DO-NOT-MERGE at (?<h>[^ \t]+)").h else null end;
def short: if length > 240 then .[0:240] + "..." else . end;
def unfenced:
  [foreach .[] as $l ({f: "", keep: false};
    .f as $f
    | if $f == "" then
        if ($l | test("^ {0,3}(```+[^`]*|~~~+.*)$")) then {f: ($l | capture("^ {0,3}(?<m>`+|~+)").m), keep: false}
        else {f: "", keep: true} end
      elif ($l | test("^ {0,3}" + $f[0:1] + "{" + ($f | length | tostring) + ",}[ \t]*$")) then {f: "", keep: false}
      else .keep = false end;
    select(.keep) | $l)];
if type != "object" or (.url | type) != "string" or (.comments | type) != "array"
then error("not a pull request with its comments") else . end
| .url as $pr
| reduce (.comments | sort_by(.createdAt // "") | .[]
          | select(.viewerDidAuthor == true or .authorAssociation == "OWNER")) as $c
    ([];
      (($c.body // "") | split("\n") | map(tidy)) as $lines
      | ($lines | unfenced) as $open
      | ([$lines[] | select(length > 0)] | last // "") as $last
      | (if ($last | startswith("Agent:")) then $last else "" end) as $sig
      | (any($lines[]; startswith("Agent:")) | not) as $bare
      | [$open[] | select(startswith("Merge hold released:")) | after("Merge hold released:")] as $released
      | (any($open[]; . == "Merge hold released: all") and $bare) as $all
      | [$released[] | head_of | select(. != null)] as $heads
      | any($released[]; head_of == null) as $plain
      | (map(select(
          if $all then false
          elif .head != null then true
          else (($plain and .sig == $sig) | not)
          end))
         | reduce $heads[] as $h (.;
             (map(.head == $h) | index(true)) as $i
             | if $i == null then . else del(.[$i]) end))
      + ([$lines[] | select(startswith("Merge hold:"))
          | {line: ., sig: $sig, url: ($c.url // ""), head: (after("Merge hold:") | head_of)}]
         | reduce .[] as $h ([];
             if $h.head != null and any(.[]; .head == $h.head) then . else . + [$h] end))
    )
| $pr, (.[] | "`\(.line | short)`, \(if .sig == "" then "unsigned" else .sig | short end), in \(.url)")
'

# Read a pull request's comments and say which merge holds stand on it. Sets
# HOLD_PR and HOLD_LINES when one does, HOLD_FAIL when the read failed, took
# longer than about five seconds or printed what the rules cannot be applied
# to, and neither of the last two when no hold stands.
#
# One `gh pr view`, run where the merge runs and given the same pull request
# and repository, so gh resolves both as it will for the merge. macOS has no
# `timeout` and the hook runs under bash 3.2, so the wait is a loop here: gh
# runs in the background with nothing of the hook's to write to, and is killed
# when its time is up. Whether it still runs is asked of the shell's own job
# table, not of the process number, which the system may have given to another
# process once gh has gone.
#
# The five seconds are for the whole command, not for each merge in it: a
# command of many merges must not keep the hook past the time Claude Code
# allows one, since a hook that is cut off says nothing at all. A merge that
# comes after the time is spent is not read, and the answer says so.
HOLD_TICKS=0
hold_running() { # <pid>
  local p
  for p in $(jobs -pr); do
    [[ "$p" != "$1" ]] || return 0
  done
  return 1
}
hold_read() { # <dir> <selector> <repository>
  local work pid rc out args=()
  HOLD_PR="" HOLD_LINES="" HOLD_FAIL=""
  if [[ "$HOLD_TICKS" -ge 50 ]]; then
    HOLD_FAIL="the gate had spent its five seconds on the merges before it in this command"
    return 0
  fi
  if ! work="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-outward-hold.XXXXXX" 2>/dev/null)"; then
    HOLD_FAIL="it has nowhere to keep gh's answer"
    return 0
  fi
  [[ -z "$2" ]] || args+=("$2")
  [[ -z "$3" ]] || args+=(-R "$3")
  (cd "$1" && GH_PROMPT_DISABLED=1 exec gh pr view ${args[@]+"${args[@]}"} --json number,url,comments) \
    >"$work/out" 2>"$work/err" </dev/null &
  pid=$!
  while hold_running "$pid"; do
    if [[ "$HOLD_TICKS" -ge 50 ]]; then
      kill -9 "$pid" 2>/dev/null || true
      HOLD_FAIL="gh had not read its comments when the gate's five seconds were up"
      break
    fi
    sleep 0.1
    HOLD_TICKS=$((HOLD_TICKS + 1))
  done
  wait "$pid" 2>/dev/null && rc=0 || rc=$?
  if [[ -z "$HOLD_FAIL" && "$rc" -ne 0 ]]; then
    out="$(LC_ALL=C tr -d '\000-\037' <"$work/err" 2>/dev/null | LC_ALL=C cut -c1-200)" || out=""
    HOLD_FAIL="gh could not read its comments${out:+: $out}"
  fi
  if [[ -z "$HOLD_FAIL" ]]; then
    if out="$(jq -r "$HOLD_JQ" "$work/out" 2>/dev/null)" && [[ -n "$out" ]]; then
      HOLD_PR="${out%%$nl*}"
      [[ "$out" != *"$nl"* ]] || HOLD_LINES="${out#*$nl}"
    else
      HOLD_FAIL="gh's answer is not one the gate can read"
    fi
  fi
  rm -rf "$work"
}

# The key a grant or policy write names and the value it gives it, for the
# prompt. The statement itself is cut to a line's length, and a long path in
# front of it would leave neither showing. A grant key is looked for first, so
# a `-c llmctx.profile=...` ahead of a grant write does not take its place: the
# protected-branch check reads the grant's key from here. Sets GRANT_WHAT.
grant_what() { # <statement>
  local words=() n i pass
  GRANT_WHAT=""
  read -r -a words <<<"$1"
  n=${#words[@]}
  for pass in grant other; do
    for ((i = 0; i < n; i++)); do
      if [[ "$pass" == grant ]]; then
        [[ "${words[i]}" =~ $grant_key_re ]] || continue
      else
        [[ "${words[i]}" =~ $policy_key_re || "${words[i]}" =~ $lowering_key_re ]] || continue
      fi
      GRANT_WHAT="${words[i]}"
      if [[ "${words[i]}" != *=* && -n "${words[i + 1]:-}" && "${words[i + 1]:-}" != -* ]]; then
        GRANT_WHAT="$GRANT_WHAT = ${words[i + 1]}"
      fi
      return 0
    done
  done
}

# ---------------------------------------------------------------- main

# Both readings. A statement of the first has its quotes and backslashes
# removed for matching, as irreversible-gate.sh does.
#
# Every awk here runs under LC_ALL=C. In a UTF-8 locale BSD awk stops with
# "multibyte conversion failure" on some text that is not ASCII, and a reading
# that stops early is a reading with statements missing.
a_sigs=()
while IFS= read -r line; do
  sig_of "$line"
  # An unwritten subcommand is the other reading's to see: with the quotes gone
  # every quoted word looks like one.
  case "$SIG" in "" | *:read | opaque) ;; *) a_sigs+=("$SIG") ;; esac
done < <(LC_ALL=C llmctx_target_action_statements "$cmd" | LC_ALL=C tr -d '\\"'"'")

plain="$(LC_ALL=C llmctx_target_without_heredocs "$cmd")"
b_group=() b_flag=() b_end=() b_text=() b_sig=()
lost=0 ended=0 covered=0
while IFS=$'\t' read -r group flag end text; do
  case "$group" in
    "!")
      lost=1 ended=1
      continue
      ;;
    ".")
      ended=1
      continue
      ;;
  esac
  sig_of "$text"
  if [[ "$SIG" == "grant:read" ]]; then
    parse_grant "$text" "$flag"
    [[ "$SKIP" -eq 1 ]] || SIG="grant"
  elif [[ "$SIG" == gh:*:read ]]; then
    # Whether it is a read is settled below, with the statement's own flags.
    SIG="${SIG%:read}"
  elif [[ "$SIG" == "policy:read" ]]; then
    parse_grant "$text" "$flag" "" policy
    [[ "$SKIP" -eq 1 ]] || SIG="policy"
  elif [[ -z "$SIG" ]]; then
    stray_of "$text"
    [[ -z "$STRAY" ]] || SIG="stray"
  fi
  case "$SIG" in "" | *:read) SIG="" ;; *) covered=$((covered + 1)) ;; esac
  b_group+=("$group")
  b_flag+=("$flag")
  b_end+=("$end")
  b_text+=("$text")
  b_sig+=("$SIG")
done < <(LC_ALL=C awk "$READER" <<<"$plain")

# No last line from the reader: it died, and what it printed is not the whole
# command. That asks whatever it did print.
if [[ "$ended" -eq 0 ]]; then
  emit ask "The outward gate could not read this command (its reader stopped part of the way through), and the command may push or write to GitHub, so it asks. Approve it if this is what you meant."
  exit 0
fi

[[ "${#a_sigs[@]}" -gt 0 || "$covered" -gt 0 ]] || silent

# The variables this command assigns or exports that move git or gh to another
# repository or another config. An assignment is a word that begins `NAME=`, or
# a bare NAME after `export` and its kin, among the unquoted words of the
# quote-aware reading. The name inside a title, a body or a file name is text.
env_names='GH_REPO|GH_HOST|GIT_DIR|GIT_WORK_TREE|GIT_COMMON_DIR|GIT_NAMESPACE|GIT_CONFIG[A-Z0-9_]*|GIT_EXEC_PATH|GIT_PUSH_OPTION[A-Z0-9_]*|HOME|XDG_CONFIG_HOME|CDPATH'
env_assign_re="^($env_names)[+]?="
env_default_re="[{]($env_names):?="
env_set=" "
if [[ "$cmd" == *GH_* || "$cmd" == *GIT_* || "$cmd" == *HOME* || "$cmd" == *CDPATH* || "$cmd" == *[\\\"\']* ]]; then
  for ((k = 0; k < ${#b_text[@]}; k++)); do
    read -r -a env_words <<<"${b_text[k]}"
    declaring=0
    case "${env_words[0]:-}" in export | declare | typeset | readonly | local | read | printf | for | select) declaring=1 ;; esac
    for w in ${env_words[@]+"${env_words[@]}"}; do
      if [[ "$w" =~ $env_assign_re ]] || [[ "$w" =~ $env_default_re ]] || { [[ "$declaring" -eq 1 ]] && [[ "$w" =~ ^($env_names)$ ]]; }; then
        env_set="$env_set${BASH_REMATCH[1]} "
      fi
    done
  done
fi
# The variables that decide which account gh acts as. A merge under one may run
# as another account than the hook reads with, and "the account gh is signed in
# as" is half of who the hold rules trust, so such a merge is not read for holds.
auth_names='GH_TOKEN|GITHUB_TOKEN|GH_ENTERPRISE_TOKEN|GITHUB_ENTERPRISE_TOKEN|GH_CONFIG_DIR'
auth_assign_re="^($auth_names)[+]?="
auth_default_re="[{]($auth_names):?="
auth_set=""
if [[ "$cmd" == *GH_* || "$cmd" == *GITHUB_* ]]; then
  for ((k = 0; k < ${#b_text[@]}; k++)); do
    read -r -a env_words <<<"${b_text[k]}"
    declaring=0
    case "${env_words[0]:-}" in export | declare | typeset | readonly | local | read | printf | for | select) declaring=1 ;; esac
    for w in ${env_words[@]+"${env_words[@]}"}; do
      if [[ "$w" =~ $auth_assign_re ]] || [[ "$w" =~ $auth_default_re ]] || { [[ "$declaring" -eq 1 ]] && [[ "$w" =~ ^($auth_names)$ ]]; }; then
        auth_set="${BASH_REMATCH[1]}"
      fi
    done
  done
fi
sets_env() { # <names, as a regex alternation>: sets ENV_HIT
  local re=" ($1) "
  [[ "$env_set" =~ $re ]] || return 1
  ENV_HIT="${BASH_REMATCH[1]}"
}

# target.sh drops a heredoc body only when the whole command has one of the
# shapes that just write text. Where it dropped nothing and the command does
# hold a heredoc, the body lines above were read as shell, which they may not
# be: an apostrophe in one is an open quote to the reader. From the `<<` on,
# that reading is not one to allow anything on.
heredoc_read=0
heredoc_re='(^|[^<])<<[^<]'
if [[ "$plain" == "$(printf '%s\n' "$cmd")" && "$cmd" =~ $heredoc_re ]]; then heredoc_read=1; fi

# A gh statement that is a read or a call for help is not a write, and must
# not stand in for one in the pairing below.
for ((k = 0; k < ${#b_sig[@]}; k++)); do
  case "${b_sig[k]}" in gh:*) ;; *) continue ;; esac
  parse_gh "${b_text[k]}" "${b_flag[k]}"
  [[ "$SKIP" -eq 0 ]] || b_sig[k]=""
done

# Does any statement change directory at all?
cmd_has_cd=0
for ((k = 0; k < ${#b_text[@]}; k++)); do
  case " ${b_text[k]} " in *" cd "* | *" pushd "* | *" popd "* | *" chdir "*) cmd_has_cd=1 ;; esac
done

# Every covered verb the quote-blind reading saw must be one the quote-aware
# reading saw too.
unmatched=""
pool=()
for ((k = 0; k < ${#b_sig[@]}; k++)); do pool+=("${b_sig[k]}"); done
for ((a = 0; a < ${#a_sigs[@]}; a++)); do
  found=0
  for ((k = 0; k < ${#pool[@]}; k++)); do
    if [[ "${pool[k]}" == "${a_sigs[a]}" ]]; then
      pool[k]=""
      found=1
      break
    fi
  done
  [[ "$found" -eq 1 ]] || unmatched="${a_sigs[a]}"
done

# Findings: what is not covered, or what writes a grant, and where its policy
# is read from.
f_kind=() f_dir=() f_why=() f_sel=() f_repo=() f_label=()
note() { # <uncovered|write> <dir> <why>
  f_kind+=("$1")
  f_dir+=("$2")
  f_why+=("$3")
  f_sel+=("")
  f_repo+=("")
  f_label+=("")
}
# A merge, to be read for merge holds once its repository's policy is known
# not to be `off`. With a reason it cannot be read, that is what is said.
note_merge() { # <dir> <statement> <selector> <repository> <why it cannot be read>
  f_kind+=("merge")
  f_dir+=("$1")
  f_why+=("$5")
  f_sel+=("$3")
  f_repo+=("$4")
  f_label+=("$2")
}
grant_hint=""
refusal=""

# What that reading saw, in the words it is written in.
case "$unmatched" in
  push) unmatched_words="git push" ;;
  grant | policy) unmatched_words="git config" ;;
  move) unmatched_words="git branch" ;;
  "gh:?") unmatched_words="gh" ;;
  *) unmatched_words="${unmatched//:/ }" ;;
esac
if [[ "$lost" -eq 1 || -n "$unmatched" ]]; then
  whole="$(llmctx_target_from_command "$cmd")"
  case "$whole" in "" | /*) ;; *) whole="$cwd/$whole" ;; esac
  [[ -n "$whole" && -d "$whole" ]] || whole="$cwd"
  if [[ "$lost" -eq 1 ]]; then
    note uncovered "$whole" "the gate could not read this command to its end (an unclosed quote or bracket), and it may push or write to GitHub"
  else
    note uncovered "$whole" "quoted text in this command reads as a command of its own ($unmatched_words), and the gate cannot tell the two apart. Passing that text through a heredoc or a file avoids this"
  fi
fi

for ((k = 0; k < ${#b_sig[@]}; k++)); do
  [[ -n "${b_sig[k]}" ]] || continue
  text="${b_text[k]}"
  label="$text"
  [[ "${#label}" -le 100 ]] || label="${label:0:100}..."
  # What it is, before where it runs: a statement that turns out not to be an
  # outward action must not ask because its directory is unknown.
  SKIP=0 ELSEWHERE=0 WHY="" NEED="" kind="uncovered"
  HOLD_ON=0 HOLD_SEL="" HOLD_REPO="" HOLD_CANT=""
  case "${b_sig[k]}" in grant | policy | move) kind="write" ;; esac
  GRANT_WHAT=""
  case "${b_sig[k]}" in grant | policy) grant_what "$text" ;; esac
  if [[ "$heredoc_read" -eq 1 && "${b_flag[k]}" == *h* ]]; then
    WHY="it follows a heredoc whose body the gate has to read as shell, so the gate cannot trust what it read of this one. Run \`$label\` as a command of its own"
    [[ "${b_sig[k]}" != gh:* ]] || WHY="$WHY, or pass its text with --body-file"
    if [[ "${b_sig[k]}" == "gh:pr:merge" ]]; then
      HOLD_ON=1
      HOLD_CANT="it follows a heredoc whose body the gate has to read as shell, so the gate cannot trust what it read of this one"
    fi
  else
    case "${b_sig[k]}" in
      gh:*)
        if [[ "${b_sig[k]}" == "gh:pr:merge" ]]; then
          HOLD_ON=1
          hold_target "$text" "${b_flag[k]}"
          [[ -n "$HOLD_CANT" || -z "$auth_set" ]] ||
            HOLD_CANT="the command sets $auth_set, so the merge may run as another account than the one the gate reads with"
        fi
        parse_gh "$text" "${b_flag[k]}"
        ;;
      grant)
        parse_grant "$text" "${b_flag[k]}"
        [[ "$SKIP" -eq 1 || "$text" =~ $grant_key_re || "$text" =~ $rename_op_re || "$text" =~ $clone_re ]] ||
          WHY="its config key is not written out, so the gate cannot tell it from a grant or a policy write"
        ;;
      opaque) WHY="its git subcommand is not written out, so the gate cannot tell whether it pushes or writes a grant" ;;
      policy) parse_grant "$text" "${b_flag[k]}" "" policy ;;
      move) WHY="it renames or copies a branch, and the grants a branch holds go with its name" ;;
      otherpush) WHY="it pushes through a git command the gate does not read the arguments of, so no grant covers it" ;;
      stray)
        stray_of "$text"
        WHY="\`$STRAY\` is in it but is not the command it starts with, so the gate cannot tell what runs or with which arguments. Run it directly for a grant to cover it"
        ;;
    esac
  fi
  [[ "$SKIP" -eq 0 ]] || continue
  # A write to another repository's config, or to the global one, is not this
  # repository's to wave through: it asks whatever the policy is here.
  [[ "$kind" != "write" || "$ELSEWHERE" -eq 0 ]] || kind="elsewhere"
  dir_of "$k"
  if [[ -z "$DIR" ]]; then
    # Whose policy applies is not known either, so this asks even where the
    # session's own repository says off.
    if [[ "$kind" == "uncovered" ]]; then kind="unplaced"; else kind="elsewhere"; fi
    note "$kind" "$cwd" "${GRANT_WHAT:+$GRANT_WHAT, in }\`$label\`: ${WHY:-${DIR_WHY:-the gate cannot tell which directory it runs in}}"
    [[ "$HOLD_ON" -eq 0 ]] || note_merge "$cwd" "$label" "" "" "${DIR_WHY:-the gate cannot tell which directory it runs in}"
    continue
  fi
  if [[ "$kind" == "elsewhere" ]]; then
    note elsewhere "$DIR" "${GRANT_WHAT:+$GRANT_WHAT, in }\`$label\`: $WHY"
    continue
  fi
  if [[ "$kind" == "write" ]]; then
    if [[ "${b_sig[k]}" == "move" ]]; then
      # Only where there is a grant to carry. git config exits 1 when no key
      # matches and higher when it could not read the config at all.
      git -C "$DIR" config --local --no-includes --get-regexp '^branch\..*\.llmctxgrant$' >/dev/null 2>&1 && rc=0 || rc=$?
      [[ "$rc" -ne 1 ]] || continue
    fi
    # A grant for a branch no grant counts on (#211). The write still asks,
    # and the prompt says what approving it would get. The branch is the one
    # the key names, which need not be the one checked out.
    if [[ "${b_sig[k]}" == "grant" && "$GRANT_WHAT" =~ $grant_branch_re ]]; then
      granted="${BASH_REMATCH[1]}"
      root="$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)" || root="$DIR"
      protected_branch "$root" "$granted"
      [[ -z "$PROTECTED_WHY" ]] || WHY="$WHY, and the grant will not count: $PROTECTED_WHY"
    fi
    # branchPolicy and irreversiblePolicy ask only where the write lowers the
    # value in effect (#401). A statement that also names outwardPolicy or the
    # protected list, or the whole section, is judged as it was.
    if [[ "${b_sig[k]}" == "policy" && "$text" =~ $lowering_key_re && ! "$text" =~ $policy_key_re ]] &&
      ! { [[ "$text" =~ $section_op_re ]] && [[ "$text" =~ $llmctx_section_re ]]; } &&
      [[ "$text" =~ $config_re ]]; then
      lowers_guard "$text" "$DIR" || continue
      note lower "$DIR" "${GRANT_WHAT:+$GRANT_WHAT, in }\`$label\`: $LOWER_WHY"
      continue
    fi
    note write "$DIR" "${GRANT_WHAT:+$GRANT_WHAT, in }\`$label\`: $WHY"
    continue
  fi
  # The branch is read here, before the command runs, and the shell reads it
  # when the statement does. A statement in front that can change the branch
  # leaves it unknown, in whichever shell or directory that statement runs. A
  # function or a loop body runs after whatever else the command holds.
  moved=""
  for ((j = 0; j < ${#b_text[@]}; j++)); do
    [[ "$j" -lt "$k" || "${b_flag[k]}" == *[fl]* ]] || continue
    [[ ! "${b_text[j]}" =~ $branch_change_re ]] || moved="${b_text[j]}"
  done
  [[ -z "$moved" || "${#moved}" -le 60 ]] || moved="${moved:0:60}..."
  # A merge is read for holds whatever is granted, and whether or not it asks
  # for another reason: the owner approving it should see a hold either way.
  # With no pull request named, gh merges the one of the branch checked out
  # when the merge runs, which a branch change in front leaves unknown.
  if [[ "$HOLD_ON" -eq 1 ]]; then
    [[ -z "$moved" || -n "$HOLD_SEL" || -n "$HOLD_CANT" ]] ||
      HOLD_CANT="it names no pull request, and \`$moved\` in this command can change the branch whose pull request it merges"
    note_merge "$DIR" "$label" "$HOLD_SEL" "$HOLD_REPO" "$HOLD_CANT"
  fi
  if [[ -n "$moved" ]]; then
    note uncovered "$DIR" "\`$label\`: \`$moved\` in this command can change the branch before this runs, and the gate reads the branch before either does. Run this command on its own"
    continue
  fi
  load_dir "$DIR"
  # Before any grant is looked at, and in place of any reason found above. On
  # a protected branch the branch is what stands in the way, whatever shape
  # the command has: the other reasons name a grant to write or a way to run
  # the command so that one covers it, and none would count here.
  # With no work tree the list is the directory's own only in a bare
  # repository. Anywhere else inside a git directory the committed list is out
  # of reach, and the built-in one must not stand in for it.
  list_root="$ROOT"
  [[ -n "$ROOT" || "$(git -C "$DIR" rev-parse --is-bare-repository 2>/dev/null)" != "true" ]] || list_root="$DIR"
  protected_branch "$list_root" "$BRANCH"
  if [[ -n "$PROTECTED_WHY" ]]; then
    WHY="$PROTECTED_WHY"
    refusal="$PROTECTED_REFUSAL"
  fi
  if [[ -z "$WHY" ]]; then
    case "${b_sig[k]}" in
      push) judge_push "$text" "${b_flag[k]}" ;;
      gh:*) cover_gh ;;
    esac
  fi
  [[ -n "$WHY" ]] || continue
  [[ -z "$GRANT_NOTE" ]] || WHY="$WHY ($GRANT_NOTE)"
  note uncovered "$DIR" "\`$label\`: $WHY"
  if [[ -n "$NEED" && -n "$BRANCH" && -n "$ROOT" && -z "$GRANT_NOTE" ]]; then
    grant_hint="$grant_hint
  git -C \"$ROOT\" config --add \"branch.$BRANCH.llmctxGrant\" $NEED"
  fi
done

[[ "${#f_why[@]}" -gt 0 ]] || silent

# The policy, for each finding's own repository. An unreadable or invalid
# policy asks, and only an explicit `off` is silent. A grant write asks even
# under `deny`: that prompt is how the owner says yes, and a policy that
# refused it would leave no way to grant anything.
#
# A merge is read for merge holds here, once its repository's policy is known
# not to be `off`: under `off` no read is made and nothing is added. A hold
# that stands asks, and so does a pull request the gate could not check. Neither
# refuses, under `deny` either: a grant still decides whether the merge is
# covered, and a hold only puts the owner's yes after the sight of it.
decision="" uncovered="" writes="" lowers="" holds="" unchecked="" policies=""
for ((k = 0; k < ${#f_why[@]}; k++)); do
  out_of_reach=0
  if ! root="$(git -C "${f_dir[k]}" rev-parse --show-toplevel 2>/dev/null)"; then
    root="${f_dir[k]}"
    # Inside a git directory that is not a bare repository's, the committed
    # policy cannot be read, so a tier below it does not speak for it.
    [[ "$(git -C "$root" rev-parse --is-bare-repository 2>/dev/null)" != "false" ]] || out_of_reach=1
  fi
  want="ask"
  if llmctx_policy_resolve_outward "$root" >/dev/null 2>&1; then
    line="outwardPolicy = $LLMCTX_OUTWARD_POLICY (source: $LLMCTX_OUTWARD_POLICY_SOURCE) in $root"
    policy="$LLMCTX_OUTWARD_POLICY"
    if [[ "$out_of_reach" -eq 1 && "$policy" == "off" && "$LLMCTX_OUTWARD_POLICY_SOURCE" != "git-local" ]]; then
      policy="ask"
      line="$line, but the committed policy cannot be read from inside a git directory, so this asks"
    fi
    case "$policy:${f_kind[k]}" in
      off:elsewhere | off:unplaced) ;;
      off:*) continue ;;
      deny:uncovered | deny:unplaced) want="deny" ;;
    esac
  else
    line="outwardPolicy could not be resolved in $root, so this asks: $LLMCTX_POLICY_ERROR"
  fi
  if [[ "${f_kind[k]}" == "merge" ]]; then
    HOLD_PR="" HOLD_LINES="" HOLD_FAIL="${f_why[k]}"
    # Its stderr goes nowhere: bash itself reports a gh that died of a signal,
    # and a hook that is noisy there is noise before the command.
    [[ -n "$HOLD_FAIL" ]] || hold_read "${f_dir[k]}" "${f_sel[k]}" "${f_repo[k]}" 2>/dev/null
    # No hold stands: the merge is as it was, and this adds nothing.
    [[ -n "$HOLD_LINES$HOLD_FAIL" ]] || continue
  fi
  [[ "$decision" == "deny" ]] || decision="$want"
  if [[ "${f_kind[k]}" == "merge" && -n "$HOLD_LINES" ]]; then
    holds="$holds$nl  \`${f_label[k]}\` merges $HOLD_PR, where:"
    while IFS= read -r hold_line; do
      holds="$holds$nl    $hold_line"
    done <<<"$HOLD_LINES"
  elif [[ "${f_kind[k]}" == "merge" ]]; then
    unchecked="$unchecked$nl  \`${f_label[k]}\`: $HOLD_FAIL"
  elif [[ "${f_kind[k]}" == "lower" ]]; then
    lowers="$lowers$nl  ${f_why[k]}"
  elif [[ "${f_kind[k]}" == "write" || "${f_kind[k]}" == "elsewhere" ]]; then
    writes="$writes$nl  ${f_why[k]}"
  else
    uncovered="$uncovered$nl  ${f_why[k]}"
  fi
  [[ "$nl$policies$nl" == *"$nl$line$nl"* ]] || policies="$policies$nl$line"
done
[[ -n "$decision" ]] || silent

reason=""
if [[ -n "$writes" ]]; then
  reason="This changes what may be pushed or written to GitHub without asking: a grant lets its branch do that, outwardPolicy decides whether the gate asks at all, and protectedBranches decides which branches no grant counts on. A change to any of them always asks, and approving this prompt is the approval:
$writes
"
fi
if [[ -n "$lowers" ]]; then
  reason="${reason}${reason:+$nl}This lowers a guard that other gates read, branchPolicy or irreversiblePolicy, or may do so. A session lowering its own guard is something the owner should see, and approving this prompt is the approval:
$lowers
"
fi
if [[ -n "$uncovered" ]]; then
  reason="${reason}${reason:+$nl}An outward action that no grant on the branch covers:
$uncovered
"
fi
if [[ -n "$holds" ]]; then
  reason="${reason}${reason:+$nl}A merge hold stands on the pull request this merges, and a merge grant does not cover merging past one. Each hold is quoted below with the signature of its comment and the comment's address. Read them before approving: only the session that placed a hold, a verdict's own release or the owner lifts one:
$holds
"
fi
if [[ -n "$unchecked" ]]; then
  reason="${reason}${reason:+$nl}The gate could not check the pull request this merges for merge holds, so it was not checked, and a hold or a DO-NOT-MERGE verdict may stand on it. Read its comments before approving:
$unchecked
"
fi
reason="$reason$policies"
if [[ -n "$grant_hint" ]]; then
  reason="$reason

A grant is the owner's yes for one branch. Writing one asks, and that prompt is the approval:$grant_hint"
fi
if [[ "$decision" == "deny" && -n "$refusal" ]]; then
  reason="$reason

The policy here is deny, so this is refused. $refusal"
elif [[ "$decision" == "deny" && -n "$grant_hint" ]]; then
  reason="$reason

The policy here is deny, so this is refused until a grant covers it."
elif [[ "$decision" == "deny" ]]; then
  # No grant was named above, so none is pointed at here.
  reason="$reason

The policy here is deny, so this is refused."
else
  reason="$reason

If this is what you meant, approve it."
fi

emit "$decision" "$reason"
