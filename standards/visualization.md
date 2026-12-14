# Visualization standard

**STATUS: proposed.** Version 1.3.

How an agent makes a chart, a diagram, an architecture illustration or any other
visual documentation, in any renderer and any output format. The aim is a visual
that is accurate first, readable second and polished third.

Section 2 says which sections a visual owes.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A format, notation, legend or label convention that a skill or a formal
   notation prescribes. A skill that draws Mermaid so the diagram renders on an
   issue tracker, labels transitions with their triggers, or defines its own
   legend keeps all of that. So does UML or BPMN.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. The renderer's defaults.

After reading this standard, read `docs/standards/visualization.md` at the root
of the project, if it exists, and the file it inherits from. A project theme
(section 8) is one such difference.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the visual is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Sections 3 and 4. For a chart, also the honesty rules in section 9 |
| Working | Saved with the work: a file, a repository, a ticket or an internal document, public or not | The same, plus: someone has looked at the rendered output (section 11) and it has no hard failure (section 12) |
| Deliverable | Made for a named audience outside the people doing the work: a client, counsel, a report, a publication | Every section, including the score, given by someone other than the author |

- The moment a sketch is saved to a file, a ticket or a document, it is at the
  working tier.
- If the tier is unclear and you can ask, ask where the visual will be used. If
  you cannot ask, treat it as working.
- A diagram in a form with its own grammar (sequence, state, swimlane, or a
  formal notation) uses that grammar in place of section 5. Everything else
  applies by tier.

## 3. Rules that hold in any renderer

These need nothing from the renderer except boxes, lines and text.

1. **Draw only what the source supports.** Never invent a relationship, a
   direction or a number. Say what the source of truth was.
2. **Pick the form from the question** (section 4). A flowchart is one option. A
   table or a paragraph is a valid answer.
3. **Label every edge that carries meaning,** briefly and in sentence case. Use
   a verb phrase for an action ("Verifies ownership", "Sends payment
   instructions") and a noun phrase for a standing relationship ("Supply
   contract", "Parent company"). A verb on a standing relationship implies
   something happened; say no more than the source supports.
4. **Say how sure each claim is, in words.** Anything not established carries
   "probable" or "unverified" in its label, and anything about a design rather
   than what happened carries "intended", "as designed" or "proposed". These
   are the words of the findings and evidence standard, so a diagram and the
   report around it read the same way. "Alleged" always names who alleges, and
   is never the author's own doubt. Line style can
   repeat this; it cannot replace it. Where the whole visual has one standing,
   say it once in the caption instead: "Shows the process as designed, not as
   observed." Where it matters what a claim rests on, say that too (section 5).
5. **An edge that moves money or assets says what moves.** In a diagram of
   specific transfers: amount, asset and date where known, and "amount unknown"
   where not. In a diagram of how money moves in general: the kind of amount,
   such as "authorized amount" or "settlement".
6. **Give the reader a direction.** Left to right for process and time. Top to
   bottom for hierarchy and decisions. Keep one direction per diagram.
7. **Stop at about fifteen nodes.** Past that, split into an overview and detail
   diagrams. Fifteen is a ceiling, not a target: split earlier when labels are
   long, edges are dense or the space is small.
8. **Add a legend** whenever more than one line style, arrowhead or color role
   appears. Put it in a caption if the renderer cannot draw one. Diagrams that
   share conventions and always travel together in one document can share one
   legend; any diagram that may be exported or passed on alone carries its own.
9. **Add a provenance line** to anything at the working tier or above: the
   baseline (what it was drawn from or checked against), the as-of date, the
   status (draft, for review, approved) and, where it could be misread, what the
   visual is not. Baseline and the status words are those of the written
   deliverables standard. A visual that only travels inside a document with a
   provenance block relies on that block; one that may be exported or passed on
   alone carries its own line.
10. **Keep a text equivalent.** Keep the editable source with the export, and
    write a prose description of what the visual shows (an SVG `<title>` and
    `<desc>`, alt text or a caption). A later reader may be an agent or a screen
    reader that cannot see the image.
11. **Keep sensitive values out.** No secrets. Truncate account numbers and
    wallet addresses. In an example, or in anything that will be published, do
    not name real people, clients or counterparties unless the person asking has
    said they may be named.
12. **Color never carries meaning alone,** and green or red never implies a
    conclusion that has not been established. An outcome that is merely
    unexplained is a caution, not a failure.

## 4. Choosing the form

| What is being shown | Form |
|---|---|
| Who is related to whom, commercially or contractually | Relationship graph |
| Who is responsible for what | Responsibility map or system context |
| Steps in order | Process flow |
| Steps across several actors | Swimlanes |
| Conditional paths | Decision tree |
| Messages exchanged over time | Sequence diagram |
| States and their transitions | State diagram |
| Events in time | Timeline |
| Movement of money or assets | Funds-flow diagram |
| System boundaries and trust zones | Architecture or data-flow diagram |
| What depends on or calls what | Dependency graph |
| Entities and how their records relate | Entity-relationship diagram |
| Containment or ancestry | Tree |
| Work against a calendar | Gantt chart or timeline |
| Alternatives side by side | Parallel paths or comparison panels |
| Quantities | A data chart (section 9) |
| Values someone will look up | A table |
| Anything that is not graph-shaped | Prose |

Where a visual mixes kinds, the dominant one decides the form and the reading
direction: a process with a few decisions in it is a process flow. A diagram
drawn in text characters is a sketch while it stays in the conversation; once
saved, it follows section 2 like any other. Screen mockups are outside this
standard.

## 5. Diagram grammar

### Nodes

- Rounded rectangles for entities and steps. Diamonds for decisions. A plain
  boundary for a group, only where containment means something.
- One border weight, corner radius and padding throughout. Peer nodes share
  dimensions where practical; never shrink text to make that work.
- A node has a title, an optional one-line role, and detail only when needed.
  Write the role in words (actor, system, data store, external party, account)
  because shape and color will not tell these apart reliably.
- Center the text in compact nodes. Left-align cards that carry several lines.
- Identify a node by a colored border and a light fill. No accent bars.

### Edges

An edge says two separate things, on two separate channels.

**The edge's standing: line style.**

| Standing | Line | Word in the label |
|---|---|---|
| What happened or what is, established | Solid | None needed |
| A design or a proposal | Dashed | "intended", "as designed", "proposed" |
| What happened or what is, not established | Dotted | "probable" or "unverified" |

Each edge takes exactly one row. An edge about a design or a proposal is dashed,
however sure the design is. Any other edge is solid when its certainty is
established and dotted when it is probable or unverified, in the words of the
findings and evidence standard.

Line style does not say what the claim rests on, and three styles are enough;
where the basis matters, put it in the label or the caption: "per signed
agreement", "per invoice", "recalled by a participant", "alleged by the
counterparty". A report that a second source confirms is established and solid,
with its basis in the label. Three distinctions to keep:

- A firsthand recollection is not an allegation. Name it as a recollection.
- A document that records a statement shows the statement was made, not that it
  is true.
- A documented procedure is "as designed" until something shows it was
  followed.

The dashed and dotted styles are for a diagram that mixes kinds of claim: what
was meant to happen against what the records show, or a proposal against the
current state. A diagram where every element has the same standing, such as a
process drawn purely as designed, is all solid and states that standing once in
its caption (rule 4). A rectangular node can carry the same three styles on its
border.

**What kind of relationship it is: arrowhead and label.**

| Kind | Arrowhead | Label |
|---|---|---|
| Process step or dependency | Open | Optional where the order is obvious |
| Communication, assistance or coordination | Open | Required: a verb phrase |
| Movement of money or assets | Small, filled | Required: what moves (rule 5) |
| Structural relationship with no direction | None | Required when not obvious: a noun phrase |
| Two-way exchange | Two edges, or one double-ended edge only where both directions mean the same | As above |

These are house conventions, not universal notation, which is why rule 8
requires the legend.

### When the renderer cannot express it

Put the meaning in the label, and say so in the legend. A label always works; a
line style sometimes does.

What one fixture showed on 2026-12-10: a seven-node funds flow drawn twice, the
SVG rasterized in Chrome and librsvg 2.61, the Mermaid 11 flowchart in Chrome
with its default layout. The fixture is not kept in this repository.

| Need | Hand-authored SVG, observed | Mermaid flowchart, observed |
|---|---|---|
| Three line styles | Yes | Solid and one built-in dotted style, both thin and hard to tell apart at a glance; a third set with `linkStyle` was too faint to read |
| Open and filled arrowheads | Yes | One filled arrowhead only |
| Ports, routing, bend radius | Yes | Chosen by the layout engine |
| Label beside the line | Yes | Label sits on the line |
| Role colors on nodes | Yes | Yes, with `classDef` |
| Title and one-line role in a node | Yes | A line break, one text size |
| Legend | Drawn | Not available; use a caption |
| Text equivalent | `<title>` and `<desc>` | `accTitle` and `accDescr` |

So a Mermaid flowchart meets section 3 through its labels and suits the working
tier. A deliverable that needs the rest of this section needs a renderer that
gives control over it. These are observations from one fixture with default
settings, not the limits of either renderer.

### Connector geometry

- Attach at the midpoint of a node side. Where several edges share a side, use
  evenly spaced ports.
- The arrowhead tip meets the node border. Shorten the line so its end sits
  inside the arrowhead; otherwise the stroke shows past the tip.
- Straight where possible, otherwise orthogonal with small rounded bends. No
  needless bends, backtracking or diagonals.
- One stroke weight. Arrowheads in proportion to the line, and in the same
  literal color as the line.
- Avoid crossings. Where one is unavoidable, make it plainly a crossing and not
  a junction.
- Never route through an unrelated node or its text. Draw edges behind nodes.
- Place a label beside a straight segment, clear of bends, arrowheads and
  borders. If a label must interrupt a line, give every such label the same
  background and clearance.
- A dashed or dotted edge needs room for about four repeats of its pattern,
  roughly 50 px, to read as non-solid. A shorter one relies on its label.

### Decisions

- A short question in sentence case ending with a question mark. Branches
  labelled `Yes` and `No`, or with the specific outcomes.
- Color a branch by its consequence, not its answer: Yes can be the adverse path.
- Keep the diamond's border solid. A dashed diamond breaks at its corners; show
  an intended decision on its edges and in its label.
- Use a diamond only where the process really branches.

## 6. Typography and copy

- One legible sans-serif family from a system font stack. No external fonts.
  Monospace only for code and identifiers.
- Sentence case. Keep proper nouns and established acronyms; expand unfamiliar
  ones in the caption.
- Three levels at most: heading, supporting text, caption.
- Verb phrases for actions, noun phrases for things, parallel wording among
  peers.
- Text is always in an ink color, never in a role color (section 8).
- Cut words before shrinking type. No text touching a border, and no single
  word stranded on a line.
- Leave slack in every node: the fallback font on another machine is wider or
  narrower than the one you measured.

## 7. Reference tokens

Sizes as the reader will see them. The reference is a 1200 px wide canvas shown
at full width. They are starting values (section 14).

| Token | Default |
|---|---:|
| Base spacing | 8 px |
| Canvas margin | 40 px |
| Node padding | 20 to 24 px |
| Node radius | 8 to 12 px |
| Node separation | 40 px minimum |
| Node border | 1.5 px |
| Connector stroke | 1.5 to 2 px |
| Bend radius | 6 to 8 px |
| Arrowhead length | 7 to 9 px |
| Edge label clearance | 8 px |
| Node heading | 20 px, semibold |
| Node body | 16 px, regular |
| Edge label | 14 px, medium |
| Caption | 13 px, regular |

**Find out where it will be placed, then draw at that size.** An embedded
figure, a standalone file, a slide and a printed page give the same diagram
different widths, and the same grammar may need a different composition for
each. If the visual will be shown narrower than 1200 px, draw it on a canvas of
that width with the same values and fit less on it; do not draw wide and let it
be scaled down. Only where the placement cannot be found out, assume 720 px for
anything embedded in a document, a README or a ticket, and the full canvas for
a standalone file. For print, work from the physical width; 10 px is 7.5 pt.

A narrower canvas makes a taller diagram: one relationship graph redrawn from
1200 px to 720 px wide took about 69 percent more height at the same displayed
width. That is the price of legible text. If the height is not acceptable, cut
content or split the diagram; do not shrink it.

No text may end up smaller than 10 px as displayed: the size in the file, times
display width, divided by canvas width. That is a floor, not a size to aim for;
the token sizes are the target. In the fixture shown at half size, the
14 px labels came out at 7 px and were barely legible, and the two arrowheads
could not be told apart.

## 8. Color

Color marks a role. It goes on borders, markers, lines and light fills. Text
stays in ink.

Reference palette. It is an example, not a brand; every value is measured.

| Role | Light | On `#FFFFFF` | Dark | On `#14181F` |
|---|---|---:|---|---:|
| Ink: primary text | `#142B49` | 14.3 | `#E6EAF0` | 14.7 |
| Ink: supporting text | `#475569` | 7.6 | `#A9B4C2` | 8.5 |
| Neutral: connector, no role | `#64748B` | 4.8 | `#8B98AB` | 6.1 |
| Primary entity | `#2B5BA2` | 6.7 | `#617FCF` | 4.6 |
| Secondary entity, infrastructure | `#018D99` | 4.0 | `#3AAEB4` | 6.7 |
| Caution, review, checkpoint | `#B68941` | 3.2 | `#C59624` | 6.6 |
| Expected or valid outcome | `#447625` | 5.4 | `#628B45` | 4.5 |
| Adverse or failed outcome | `#C2505B` | 4.6 | `#E16E7E` | 5.7 |

The numbers are WCAG contrast ratios against the canvas.

- **Fills** are the role color mixed into the canvas: 10 percent on light, 16
  percent on dark. Primary ink on any of these fills measures at least 11.4:1,
  supporting text at least 6.5:1.
- **Targets:** 4.5:1 for text, 3:1 for lines and borders against the canvas.
- **Separation:** every pair of the five role colors stays distinguishable under
  simulated red-green color blindness (worst pair 8.2 light, 8.1 dark, against a
  target of 8) and under full color vision (15.0 and 15.1, against a floor of
  15). Measured on 2026-12-10 as OKLab distance times 100, with the Machado,
  Oliveira and Fernandes (2009) simulation at full severity, using the palette
  validator in the `dataviz` skill bundled with Claude Code. The worst pairs sit
  on their thresholds, so changing any value means measuring again.
- **The neutral is not separable from the two entity colors by color alone**
  (distances of 9 to 12). Read it as "no role", and never ask a reader to tell a
  neutral line from a primary one by hue.
- **Set the canvas background explicitly.** A transparent export placed on a
  dark page loses its text.
- **Write literal color values in a standalone SVG.** A CSS variable renders
  black in librsvg (checked on 2.61).

**Themes.** A project theme maps its own values onto these roles. It must meet
the same targets on its own canvas, in each mode it supports, and it may not
merge or drop a role. Expect a brand kit to supply fewer usable role colors than
it lists; fill the gaps from this palette and say so.

## 9. Data charts

This section needs no other tool. Claude Code bundles a `dataviz` skill that is
not part of this repository and that Codex does not have. Where it is loaded, it
governs the mechanics below and supplies a validated palette; these rules are
the floor that holds without it. Where a declarative spec is wanted, write
Vega-Lite.

**Form follows the question.**

| Question | Form |
|---|---|
| How do categories compare? | Bars |
| How did it change over time? | Line |
| Are two measures related? | Scatter |
| How are values spread? | Histogram or box plot |
| What are the parts of a whole? | Stacked bar, or a table |
| What is the one number? | A stated figure with its context, not a chart |
| What is the exact value? | A table |

**Honesty.**

- Label units, period and source. Say when the source is unknown.
- Bars start at zero. Any other truncated or logarithmic axis is stated on the
  chart. Never scale to exaggerate a difference.
- One y-axis. Two measures on different scales become two charts, or are
  indexed to a common base.
- Missing is not zero: show a gap, not a point on the axis.
- Mark what is measured, what is estimated and what is projected. Show
  uncertainty where it changes the reading.
- Comparable panels share a scale.
- Annotate only what bears on the decision. Do not imply cause from correlation.

**Color and labels.**

- Color has one job per chart: identity (distinct hues), magnitude (one hue,
  light to dark), polarity (two hues around a neutral midpoint) or state (the
  caution, expected and adverse roles, each with a label).
- A series keeps its color when a filter changes which series are shown. When
  the distinct colors run out, group the remainder as "Other" or split into
  small multiples.
- Two or more series get a legend, and direct labels where there are few. Do not
  print a number on every point.
- Text is in ink. Gridlines and axes stay quiet. No 3D and no decoration.

## 10. Composition

- Align to shared axes. Equal spacing among peers. Leave negative space.
- Reserve room for edge labels before routing edges.
- Keep related things close. Prefer proximity to nested containers.
- Title, legend, caption and provenance sit outside the main flow.
- Size the canvas to the diagram when it will be embedded in a document, not to
  a slide.

## 11. Export and inspection

- Prefer editable SVG, with a PNG at about twice the display size for sharing.
  Use the destination's format where it requires one.
- Keep the authored aspect ratio. Everything sits inside the canvas with its
  margin.
- **Look at the rendered output, not the source.** Open the exported file at the
  size it will be shown and again zoomed in. Check every exported file.
- Where you cannot render it yourself, as with Mermaid that only renders on a
  tracker, a person at the destination does the looking. Until someone has, hand
  it over marked "not rendered", and never report it as checked.
- Check arrow tips, ports, bends, label clearance, wrapping, contrast, and
  consistency across related visuals.
- Where a second rasterizer is at hand, render with both. The fixture matched
  between Chrome and librsvg apart from font metrics.
- Keep the original when revising a delivered visual, and name the revision.

## 12. Quality check

### Hard failures

Any one of these means the visual is not ready, whatever it scores.

- A relationship, direction, value or claim that is wrong, misleading or not
  supported by the source.
- An edge whose endpoints or direction a reader could mistake, or a crossing
  that reads as a junction.
- An edge passing through unrelated text or an unrelated node, or labels that
  overlap.
- Clipped content, a broken arrowhead, or text smaller than 10 px as displayed.
- A missing unit, a misleading scale, or a missing certainty word or source
  where one was needed.
- Any breach of a section 3 rule that applies: a secret or a full account
  identifier shown, color as the only carrier of a meaning, a missing legend
  or provenance line (its own or its document's), or a missing text equivalent.
- A visual reported as checked when nobody has looked at the rendered output.

### Score

For the deliverable tier. Score each category from 0 to 10; the total is the sum
of score divided by 10, times weight.

| Category | Weight | Inspect |
|---|---:|---|
| Semantic accuracy | 25 | Data, relationships, directions, certainty |
| Connectors and marks | 20 | Edge geometry, endpoints, labels; for a chart, marks and axes |
| Layout and composition | 20 | Alignment, spacing, reading order, balance |
| Typography and copy | 15 | Hierarchy, legibility, wording |
| Color | 10 | Roles, contrast, not color alone |
| Export | 10 | Fidelity, clipping, portability, resolution |

Anchors: 10 is clean and verified, 8 has small issues that stop nothing, 6 has
noticeable issues, 4 needs substantial revision, 0 is absent or wrong.

- 90 or more, with no category under 8 and no hard failure: ready.
- 80 or more but not ready by the line above: not ready; small refinements.
- Under 80: not ready; revise.

Four conditions make the score mean something:

- Each category score names what was inspected. A score given without opening
  the rendered file is not a score.
- Someone other than the author does the grading: a second agent or a person.
  Say who scored it. An author's own score is an estimate, and a point or two
  either side of 90 is not a difference it can show. Where nobody else can
  grade it, say so and deliver it as scored by its author only, not as ready.
- Never adjust a score to cross a threshold. Revise the visual, or stop and list
  what remains.
- Revise at most three rounds. Then change the form or the renderer, or deliver
  with the open issues listed. Do not keep polishing an approach that keeps
  producing the same defect.

## 13. Working order

1. Settle the tier, the audience, the question, the source of truth, the output
   format and where the visual will be placed.
2. Choose the form (section 4), respecting any required notation or named
   format.
3. Settle roles, labels, certainty and layout before any styling.
4. Draw. Where the renderer cannot express something, put it in the label
   (section 5).
5. Working tier and above: render it and look at it, or hand it over marked
   "not rendered" for a person to look at (section 11). Clear the hard failures.
6. Deliverable tier: inspect at display size and zoomed in, have someone other
   than the author score it, and revise within the three-round limit.
7. Hand over the export, the editable source and the text equivalent. State the
   assumptions, anything that was not verified and any open issue. Never report
   a check that was not run.

## 14. What is measured and what is not

- Measured: the palette's contrast and separation figures, and the renderer
  observations in section 5, on the dates and versions stated.
- Not yet calibrated: the tokens, the 10 px floor and the 720 px assumption in
  section 7, the weights and thresholds in section 12, and the fifteen-node
  limit. They are house defaults, to be revised after use on real work.
- Tried on real work once: a five-node relationship graph at the deliverable
  tier, on 2026-12-11, led to the changes in 1.1 (edge label wording, evidence
  basis, placement before canvas, shared legends, who scored). It did not
  exercise dashed edges, arrowheads, print or more than five nodes.
- 1.2 adds the project and org layers to section 1, and takes its certainty
  and status words from the findings and evidence and written deliverables
  standards, so that a diagram and the report around it use the same words.
  The three line styles are unchanged; the table now gives each edge exactly
  one, and words such as "reported by" moved from the dotted row to the basis,
  where they belong.
- 1.3 brings three things into line with the two standards written after this
  one. The provenance line holds a baseline, the written deliverables word,
  because "basis" is now a defined field in findings and evidence, and a visual
  inside a document can rely on that document's provenance block. The score
  anchors no longer use "minor" and "block", which read as severity words there.
  And the score at the deliverable tier comes from someone other than the
  author, as the written deliverables checklist does. No rule about how a
  visual is drawn changed.
- Not built: a token file, reference components, automated checks and example
  fixtures. This document is the whole of the standard for now.
