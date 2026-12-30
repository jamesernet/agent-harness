# Decide whether to write

Read this before interviewing and again before writing. Missing approval is not
a rejection: show the exact plan and ask only if existing authorization does not
cover it. A request to activate does not make activation part of this skill.

```mermaid
flowchart TB
    accTitle: Decide whether private setup files may be prepared
    accDescr: The interview first requires a confirmed private repository and contained regular output paths. A conflict or changed starting state needs a new decision. Cancellation or absent approval writes nothing. An approved unchanged plan keeps the existing files; an approved changed plan writes only the two private artifacts.
    O{"Private owner confirmed?"}
    O -->|"No or unknown"| Q["Ask for private owner"]
    O -->|"Yes"| P{"Output paths safe?"}
    P -->|"No"| R["Reject paths"]
    P -->|"Yes"| C{"Conflict or changed files?"}
    C -->|"Yes"| D["Resolve; refresh diff"]
    C -->|"No"| A{"Exact plan approved?"}
    A -->|"No or cancelled"| N["Write nothing"]
    A -->|"Yes"| U{"Files already match?"}
    U -->|"Yes"| K["Keep unchanged"]
    U -->|"No"| W["Prepare fragment and note"]
```

*Write decision as designed; draft, for review, 29 Dec 2026. Baseline: `661c0d0`;
sources: [the interview](SKILL.md) and [ADR-006](https://github.com/jamesernet/agent-harness/issues/418).
The baseline pins the interview source used for this diagram re-check.
Re-checked at `661c0d0`, after #763 aligned the text equivalent below with these
nodes; no node changes. No live enforcement or completed setup is claimed.*

Text equivalent: first establish a private output owner. For an unknown or
public destination, ask for an existing private one: that is a question, not a
path rejection. Within a confirmed private worktree, reject escaping paths, Git
metadata, symlinks and nonregular outputs. Resolve a conflict or concurrent edit before presenting a fresh diff.
If the owner cancels, or approval does not cover the plan, write nothing. If the
approved files already match, leave them alone. Otherwise prepare only the two
reviewed private artifacts. Activation is a separate operation.
