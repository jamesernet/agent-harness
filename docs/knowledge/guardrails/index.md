# Guardrails

The checks that stop or warn before a mistake, where each one runs, and what is left unchecked on purpose.

- [Gates](gates.md): The three Claude hooks that run before a tool call and can refuse it, and what each one judges.
- [Notices](notices.md): The two Claude hooks that run when a session opens and can warn but never refuse.
- [Git backstop](git-backstop.md): The Git pre-commit hook that applies the branch rule to every committer, and why it can warn where a gate can ask.
- [Policy resolution](policy-resolution.md): The four tiers a setting is looked up through, and how to see which tier answered.
- [What is not checked](not-checked.md): The actions no hook judges and the limits of the checks that exist, each left that way on purpose.
