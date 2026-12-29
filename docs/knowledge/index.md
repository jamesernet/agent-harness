---
okf_version: "0.3"
---

# agent-harness knowledge

What agent-harness is made of and how its parts relate, written for a person or
an agent who has to change it or adopt it. Each concept says what a thing is,
points at the file that is the authority for it, and links to its neighbours.
The code, `README.md` and the `docs/` references stay the authority; nothing
here restates a value that lives there.

Every concept is a draft: written from the source at one commit and not yet
reviewed by the owner.

A concept becomes `stable` when the owner has read it against its cited sources
and found it true. The change that marks it sets `status: stable` and adds a
`verified` entry, with the owner as `by` (`human:<id>`) and the time of the
reading as `at`,
and its pull request names the commit the sources were read at. Only the owner
marks a concept stable: an agent never writes `stable` or `verified`, and a
passing knowledge test is not a verification. A later edit that changes what a
concept says sets it back to `draft`, unless the owner verifies it again in the
same change. Review starts with [Language](language/index.md), because the
other areas use its words. Decisions are recorded as issues titled `ADR-NNN`, and
the names used here follow
[ADR-003](https://github.com/jamesernet/agent-harness/issues/159).

## Start from a question

- Why is the harness shaped this way? [Agentic Operating Principles](../agentic-operating-principles.md)
- Which of its rules are actually enforced? [Operating rules: status](../operating-rules-status.md)
- What does installing this change on my machine? [Source to installed](install/data-flow.md)
- What will it never overwrite? [What install owns](install/ownership.md)
- Something stopped my agent from committing or pushing. What was it? [Gates](guardrails/gates.md)
- How do Claude Code and Codex sessions work together, in one picture? [Cross-agent workflow](agents/cross-agent-workflow.md)
- How does a Claude Code session reach a Codex session, or another Claude session? [Session messages](agents/session-messages.md)
- What are the ideas behind how sessions talk to each other? [Session message principles](agents/session-message-principles.md)
- How does one agent hand a slice of work to the other without widening its access? [Delegation to the other agent](agents/delegation.md)
- Which model does a subagent run on, and when does the agent ask first? [Subagent models](agents/subagent-models.md)
- Why did a setting resolve the way it did? [Policy resolution](guardrails/policy-resolution.md)
- Which skills does a project get, and why not all of them? [Bundles](skills/bundles.md)
- What should a new skill be called? [Naming a skill](skills/naming-rule.md)
- Which shared standards apply to code, documents and visuals? [Deliverable standard](language/deliverable-standard.md)
- A word here means something specific. Which meaning? [Words that are always qualified](language/qualified-words.md)
- What does a term like claim, verdict, grant or brief mean here? [Terms A–Z, in Language](language/index.md)
- Who holds this ticket, and how does a session take one? [Claim](language/claim.md)
- What does a pull request need before it can merge? [Verdict](language/verdict.md)
- Why is the configuration still called llmctx? [Frozen names](language/frozen-names.md)
- How does a project say what it needs to run and deploy? [Environment declaration](environments/environment-declaration.md)
- Which outside services does any of this call? [External services](integrations/external-services.md)

## Areas

- [Language](language/index.md): The words this repository uses with one meaning each.
- [Install](install/index.md): How files in this repository become configuration in a provider account, and who owns what afterwards.
- [Guardrails](guardrails/index.md): The checks that stop or warn before a mistake, where each one runs, and what is left unchecked on purpose.
- [Skills](skills/index.md): How skills are named, grouped into bundles and chained, one concept per family.
- [Agents](agents/index.md): The three things called an agent here, which are installed and which are copied out, how one running session reaches another, and how one hands the other agent a slice of work.
- [Environments](environments/index.md): How a project declares what it needs, how a machine binds a work context to it, and what is checked at session start.
- [Integrations](integrations/index.md): The services outside this repository that the skills and checks touch, and where the harness stops.
