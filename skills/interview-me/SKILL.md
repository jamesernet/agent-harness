---
name: interview-me
description: Interview the user about a plan or design, one question at a time, with a recommended answer for each. Use when the user says "interview me", asks to be walked through a plan or a set of decisions as questions they answer, or wants to stress-test a plan or gather requirements before building. Not for reformatting an existing answer as a Q&A list.
---

Interview me relentlessly about every aspect of this plan until we reach a shared understanding. Walk down each branch of the design tree, resolving dependencies between decisions one-by-one. For each question, provide your recommended answer.

Ask the questions one at a time, waiting for feedback on each question before continuing. Asking multiple questions at once is bewildering.

If a question can be answered by exploring the codebase, explore the codebase instead.

## Variant: with docs

When asked to interview "with docs" (or when decisions should outlive the
conversation), also apply [domain-modeling](../domain-modeling/) as we go:
record each resolved decision as an ADR and grow the glossary, per domain-modeling's
`ADR-FORMAT.md` and `CONTEXT-FORMAT.md`. Same interview, durable output.
