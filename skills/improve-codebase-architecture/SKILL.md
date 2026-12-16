---
name: improve-codebase-architecture
description: Scan a codebase for deepening opportunities, present them as a visual HTML report, then interview you about whichever one you pick.
disable-model-invocation: true
---

# Improve Codebase Architecture

Surface architectural friction and propose **deepening opportunities** — refactors that turn shallow modules into deep ones. The aim is testability and AI-navigability.

This command is _informed_ by the project's domain model and built on a shared design vocabulary:

- Run the `/codebase-design` skill for the architecture vocabulary (**module**, **interface**, **depth**, **seam**, **adapter**, **leverage**, **locality**) and its principles (the deletion test, "the interface is the test surface", "one adapter = hypothetical seam, two = real"). Use these terms exactly in every suggestion — don't drift into "component," "service," "API," or "boundary."
- The project's domain docs (see `docs/agents/domain.md` — the `CONTEXT.md` glossary, or an OKF (Open Knowledge Format) `docs/knowledge/` + `docs/architecture/domain-model.md`) give names to good seams; ADRs in `docs/adr/`, and enforced principles in `docs/architecture/principles.md` where present, record decisions this command should not re-litigate.

## Process

### 1. Explore

Read the project's domain docs (per `docs/agents/domain.md` — the `CONTEXT.md` glossary, or in an OKF repo `docs/knowledge/index.md` + `docs/architecture/domain-model.md`), any ADRs in the area you're touching, and — in OKF repos — the enforced principles in `docs/architecture/principles.md`, first.

Walk the codebase with read-only subagents for two jobs: enumeration (module lists, call sites, test coverage per directory) and focused exploration that follows a thread. Use the managed `scout` where available; for focused exploration use the native role (`Explore` in Claude Code, `explorer` in Codex) or an available equivalent. Check which roles the active tool exposes before naming one, and give each a bounded scope and output contract. If it cannot run subagents, explore in the current session and report that limitation; this is not independent review. Don't follow rigid heuristics — explore organically and note where you experience friction:

- Where does understanding one concept require bouncing between many small modules?
- Where are modules **shallow** — interface nearly as complex as the implementation?
- Where have pure functions been extracted just for testability, but the real bugs hide in how they're called (no **locality**)?
- Where do tightly-coupled modules leak across their seams?
- Which parts of the codebase are untested, or hard to test through their current interface?

Apply the **deletion test** to anything you suspect is shallow: imagine deleting it. If the complexity vanishes, it was a pass-through, which is the signal you want. If the complexity reappears across its callers, it was earning its keep.

### 2. Present candidates as an HTML report

Write a self-contained HTML file to the OS temp directory so nothing lands in the repo. Resolve the temp dir from `$TMPDIR`, falling back to `/tmp` (or `%TEMP%` on Windows), and write to `<tmpdir>/architecture-review-<timestamp>.html` so each run gets a fresh file.

The report uses **Tailwind via CDN** for layout and styling, and **Mermaid via CDN** for diagrams where a graph/flow/sequence reliably communicates the structure. Mix Mermaid with hand-crafted CSS/SVG visuals — use Mermaid when relationships are graph-shaped (call graphs, dependencies, sequences), and hand-built divs/SVG when you want something more editorial (mass diagrams, cross-sections, collapse animations). Each candidate gets a **before/after visualisation**. Be visual.

For each candidate, render a card with:

- **Files** — which files/modules are involved
- **Problem** — why the current architecture is causing friction
- **Solution** — plain English description of what would change
- **Benefits** — explained in terms of locality and leverage, and how tests would improve
- **Before / After diagram** — side-by-side, custom-drawn, illustrating the shallowness and the deepening
- **Recommendation strength** — one of `Strong`, `Worth exploring`, `Speculative`, rendered as a badge

End the report with a **Top recommendation** section: which candidate you'd tackle first and why.

**Use the project's domain vocabulary for the domain, and the `/codebase-design` vocabulary for the architecture.** If the domain docs define "Order," talk about "the Order intake module" — not "the FooBarHandler," and not "the Order service."

**ADR & principle conflicts**: if a candidate contradicts an existing ADR — or, in an OKF repo, an **enforced** principle in `docs/architecture/principles.md` — only surface it when the friction is real enough to warrant revisiting the decision. Mark it clearly in the card (e.g. a warning callout: _"contradicts ADR-0007 — but worth reopening because…"_, or _"contradicts enforced principle #2 (append-only)…"_). Don't list every theoretical refactor a decision forbids, and don't flag *aspirational* principles this way — they're guidance, not guardrails.

See [HTML-REPORT.md](HTML-REPORT.md) for the full HTML scaffold, diagram patterns, and styling guidance.

**Look at the report before the user does.** Render it with headless Chrome or Chromium.
- On Linux: `google-chrome`, `google-chrome-stable`, `chromium` or `chromium-browser`.
- On macOS: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"` or `"/Applications/Chromium.app/Contents/MacOS/Chromium"`, quoted, because the paths contain spaces.

```sh
<chrome> --headless --hide-scrollbars --window-size=1280,<height> --virtual-time-budget=10000 \
  --screenshot=<tmpdir>/architecture-review-<timestamp>.png file://<path>
```

Make `<height>` tall enough for the whole report: about 600px per candidate card is a safe start, and a cut-off last card means it was too short. A PNG taller than about 2000px is shown shrunk when you open it, and on a long report the diagram labels become too small to check. So check a long report one candidate at a time: render a copy with the other `<article>`s removed. The time budget lets Tailwind and Mermaid finish; the scaffold's `deterministicIds: true` stops later Mermaid diagrams coming out blank under it, because Mermaid otherwise names each diagram from the clock, which barely moves under the budget. Open the PNG with the Read tool and check it against the Geometry rules in HTML-REPORT.md: every diagram drew, nothing sits outside its panel or on top of something else, every arrow ends on the box it names. Fix the file and render again until it is clean.

A grep cannot stand in for this. It tells you a string is present, not where it landed: in one project, loose greps gave five false positives (`Roboto` matching /robot/, `Grouped` matching /red/, the SVG namespace matching /http/, `width="70"` missing a CSS `width: 70px`, an attribute check missing a group transform) and one true positive was talked away because the numbers matched. If no headless browser is available, read the source against the Geometry rules instead: each coordinate's frame, the summed heights against each budget, and every arrow's endpoints. Then tell the user the report was checked by reading, not by rendering.

Then open it for the user — `xdg-open <path>` on Linux, `open <path>` on macOS, `start <path>` on Windows — and tell them the absolute path.

Do NOT propose interfaces yet. After the file is written, ask the user: "Which of these would you like to explore?"

### 3. Interview loop

Once the user picks a candidate, run the `/interview-me` skill to walk the design tree with them — constraints, dependencies, the shape of the deepened module, what sits behind the seam, what tests survive.

Side effects happen inline as decisions crystallize — run the `/domain-modeling` skill to keep the domain model current as you go:

- **Naming a deepened module after a concept not in the domain docs?** Add the term via the write path for the repo's layout — a `CONTEXT.md` glossary line, or an OKF concept doc plus its index links (`/domain-modeling` handles both; see its `OKF-FORMAT.md`). Create files lazily if they don't exist.
- **Sharpening a fuzzy term during the conversation?** Update the domain docs right there.
- **User rejects the candidate with a load-bearing reason?** Offer an ADR, framed as: _"Want me to record this as an ADR so future architecture reviews don't re-suggest it?"_ Only offer when the reason would actually be needed by a future explorer to avoid re-suggesting the same thing — skip ephemeral reasons ("not worth it right now") and self-evident ones.
- **Want to explore alternative interfaces for the deepened module?** Run the `/codebase-design` skill and use its design-it-twice parallel sub-agent pattern.
