---
type: Concept
title: Policy resolution
description: The four tiers a setting is looked up through, and how to see which tier answered.
tags: [guardrails, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-16T05:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/69a052eaebca33f0fd70592fd2b6508dc55e3073/docs/repository-policy.md
    title: "Repository policy reference, Resolution"
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/policy.sh
    title: "Policy library"
  - id: invalid-irreversible
    resource: https://github.com/jamesernet/agent-harness/pull/265
    title: "Invalid irreversible-policy diagnostics and branch isolation"
  - id: branch-keys
    resource: https://github.com/jamesernet/agent-harness/issues/323
    title: "A bad value in an unrelated policy key switches off the branch gate and the git backstop"
  - id: narrow-callers
    resource: https://github.com/jamesernet/agent-harness/issues/369
    title: "A bad value in another policy key switches off worktree.sh new's check of the protected upstream"
  - id: codex-fallback
    resource: https://github.com/jamesernet/agent-harness/issues/396
    title: "When the branch keys do not resolve, the Codex gate's own read ranks a global protected list above the repository's file"
  - id: local-only
    resource: https://github.com/jamesernet/agent-harness/issues/399
    title: "The policy resolver never reads llmctx keys set through a repo-local include or config.worktree"
  - id: outward-reads
    resource: https://github.com/jamesernet/agent-harness/issues/390
    title: "The outward and Codex gates and agent-delegate still read the protected list through the whole-file resolver"
  - id: one-list
    resource: https://github.com/jamesernet/agent-harness/issues/484
    title: "The four command gates read a command through one shared reader"
---

# Policy resolution

A policy value is looked up in up to four places, and the first that answers
wins:[^policy]

1. the repository's local Git configuration;
2. the committed `.llmctx.json`;
3. global Git configuration, where the key supports it;
4. the built-in default.

The repository's local Git configuration means `.git/config` alone. A value in
a file it includes, or in a worktree's `config.worktree`, is not read. A
session can edit such a file freely, so reading it would get round the outward
gate's prompt on `git config` writes to `outwardPolicy` and
`protectedBranches`, and to `branchPolicy` and `irreversiblePolicy` when a write
lowers them.[^local-only] `llmctx.contextProfile`, which is not a
policy key resolved here, is the exception: it is read from every scope.

So a strict setting can be committed with a repository, and a local override
stays local. `bin/lib/policy.sh` is the authority for the lookup, and both the
branch [gate](gates.md) and the [Git backstop](git-backstop.md) read through
it.[^lib]

`agent-harness explain <key>` prints the effective value and names the tier that
supplied it.[^policy]

For an invalid effective `irreversiblePolicy`, `explain` reports an error instead
of a normal value, and `repo diff` reports a conflict. An independently valid
branch policy still reaches the branch gate and Git backstop.[^invalid-irreversible]

The same holds for every key those two do not read. They resolve the branch
rule from the schema version, the repository profile, `branchPolicy` and
`protectedBranches`, through `llmctx_policy_resolve_branch` in
`bin/lib/policy.sh`, and from nothing else. An invalid value in any other key,
such as a misspelt `mergePolicy` or an `environment` block that does not
validate, leaves their answer unchanged, and `explain` and `repo diff` still
report it. A value the resolver rejects in one of the four makes both
allow.[^branch-keys]

`worktree.sh new`, `worktree.sh status`, `worktree.sh sweep` and
`agent-harness msg` read the protected list the same way: `new` to decide
whether to check the current branch against its remote before choosing a base,
and to name the trunk when it starts from a branch that is not protected,
`status` to decide which branches count as landed and which are protected, a
list `reclaim` reads to keep a worktree on a protected branch, `sweep` to keep a
protected branch off the branches it offers to delete, `msg` to decide whether
the branch can name the sending session.[^narrow-callers] Where the four do not
resolve, `sweep` offers nothing for deletion, the other three still read the
list, as the Codex gate does below, and `new` (from a branch) and `status` say
so in one line.[^one-list]

The Codex gate and `agent-harness delegate` read it the same way too: the gate
to refuse a push to a protected branch, `delegate` to refuse a worktree on
one. With a bad value in another key, both get the list the branch gate
gets, so the committed file outranks a global one in either direction. Where
the four do not resolve, `delegate` refuses, and the gate reads the list in
the resolver's order: repo-local Git config, the file, global Git config, then
`main` and `master`, passing over a value of only
spaces.[^codex-fallback] The outward gate is the exception: it reads the list with the rest
of the file, and protects every branch when the file does not
resolve.[^outward-reads]

That fallback read is `llmctx_policy_protected_list` in `bin/lib/policy.sh`,
and `llmctx_policy_is_protected` there is the one test of whether a branch is
on the list, for every gate and tool that asks. `llmctx_policy_glob_protected`
answers the same for a push's wildcard destination, matching it against each
branch's full ref as git does, so `refs/heads/*` reaches `main` and
`feature/*` reaches nothing. Both take the list's entries as written, never as
patterns matched against files. The default list is written there and nowhere
else.[^one-list]

The keys `agent-harness explain` accepts are resolved this way. Not every key has every
tier: the repository profile has no global tier, so it comes from the
repository or from the default.[^lib]

Who reads a key differs. `branchPolicy`, `irreversiblePolicy` and
`outwardPolicy` are read by hooks. `mergePolicy` is read by skills: it says what a session may do with a pull
request it has finished, and it does not change the rule that nothing is pushed
or opened without being asked.[^policy]

The keys themselves are described under
[Repository policy](../language/repository-policy.md).

[^policy]: Repository policy reference, Resolution, `docs/repository-policy.md`.
[^lib]: Policy library, `bin/lib/policy.sh`.

[^invalid-irreversible]: Invalid irreversible-policy diagnostics and branch isolation, PR 265.

[^branch-keys]: A bad value in an unrelated policy key, issue 323.

[^narrow-callers]: A bad value in another policy key switches off worktree.sh new's check of the protected upstream, issue 369; the same for worktree.sh status, issue 382.
[^codex-fallback]: When the branch keys do not resolve, the Codex gate's own read ranks a global protected list above the repository's file, issue 396.
[^local-only]: The policy resolver never reads llmctx keys set through a repo-local include or config.worktree, issue 399.
[^outward-reads]: The outward and Codex gates and agent-delegate still read the protected list through the whole-file resolver, issue 390.
[^one-list]: The four command gates read a command through one shared reader, issue 484, first and third slices.
