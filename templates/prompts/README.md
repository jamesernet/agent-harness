# Prompt starters

Copyable Markdown for framing a task in a chat or coding-agent session. These
are initial starters with [worked examples](worked-examples.md) from public harness
tasks; they have not been benchmarked. They use ideas from the
[DAIR.AI prompt elements guide](https://www.promptingguide.ai/introduction/elements);
the [reference map](../../docs/references.md) explains that relationship.

| Starter | Use when | What it adds |
|---|---|---|
| [Research](research.md) | You need an evidence-backed answer to a bounded question. | Source requirements, freshness, uncertainty and a stopping point. |
| [Discussion](discussion.md) | You want to explore a question or weigh a decision in conversation. | Assumptions to challenge, desired depth and what would move the discussion forward. |
| [Coding](coding.md) | You need a bounded change in an existing repository. | Repository context, acceptance criteria, verification and authorized actions. |

## Using a starter

Copy the contents of the chosen file into your session. Replace the square-bracket
placeholders, delete fields that do not help, and attach or paste the inputs the
assistant can actually access. All three share goal, context, inputs, constraints,
expected output and success criteria. No particular provider or tool is required.

For research, say whether browsing is available. If it is unavailable, ask for a
bounded synthesis of supplied sources and name what still needs verification.
For discussion, choose exploration or a recommendation rather than filling in
a conclusion in advance. For coding, make the authorized action concrete.

Examples of suitably bounded tasks, using invented projects:

- Research: compare two public data formats for a fictional library catalogue,
  using primary documentation current as of a specified date.
- Discussion: weigh weekly versus monthly releases for an imaginary volunteer
  project, challenging assumptions about maintenance time.
- Coding: fix a fictional catalogue CLI that rejects titles containing spaces,
  with a reproduction command and the relevant test command supplied.

## Starters, skills and agents

A starter frames the request. A [skill](../../skills/README.md) supplies a
repeatable procedure; an [agent template](../agents/README.md) supplies a point
of view. Use them together when useful: a coding request can name `diagnose-bugs`
or `tdd`, and a discussion can use `interview-me` to clarify a decision. When a
skill already owns the procedure, link to it instead of copying its steps.

For a report, review or decision memo, follow the
[written-deliverables standard](../../standards/written-deliverables.md) and
[findings-and-evidence standard](../../standards/findings-and-evidence.md),
using the [report](../deliverables/report.md) or
[decision-memo](../deliverables/decision-memo.md) template where appropriate.
In a standalone chat, supply any standard you want applied as task context.

These files are copied or pasted by the user, not installed or automatically
loaded. They do not carry the harness's rules into a separate chat. In a
repository, its instructions remain the source of project conventions; the
[Git workflow](../../rules/git-workflow.md) records the harness's Git rules.
