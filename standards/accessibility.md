# Accessibility standard

**STATUS: adopted.** Version 1.0.

How an agent makes something a person uses or reads, so that a person who uses a
screen reader, a keyboard, magnification, captions or a high-contrast setting
can use it too: a web page, an interface component, an HTML artifact, a document,
or a command's terminal output. The aim is output that works for those people
first and that says honestly how far it was checked.

Visuals follow the [visualization standard](visualization.md), which already
requires their text equivalent and their contrast. Documents follow
[written deliverables](written-deliverables.md). A finding about an
accessibility barrier follows [findings and evidence](findings-and-evidence.md).
An audit of a running interface is the `review-product-ux` skill's procedure;
this standard says what is built, not how to audit it.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A conformance method or test procedure that a skill or a formal method
   prescribes. A legal or contract obligation that names a different target,
   such as WCAG 2.1 AA, EN 301 549 or Section 508, is held at item 2, not
   here. `review-product-ux` keeps its own audit procedure and severity scale.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/accessibility.md` at the root
of the project, if it exists, and the file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds. A target or a priority stated in the project's
`ACCESSIBILITY.md` (section 3) counts as a stated difference too.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the work is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Sections 4 to 8 for each surface it touches |
| Working | Saved with the work: a file, a repository, a ticket or an internal document | The same, plus the checks in section 9 that the surface allows, and no hard failure (section 10) |
| Deliverable | Made for a named audience outside the people doing the work: the users of a shipped product, a client, a publication | Every section, including a keyboard pass and a screen-reader pass (section 9) run by someone other than the author |

- The moment a sketch is saved to a file, a ticket or a document, it is at the
  working tier.
- If the tier is unclear and you can ask, ask who will use it. If you cannot
  ask, treat it as working.

## 3. Target and claims

1. **The target is WCAG 2.2 level AA,** unless section 1 sets another. It applies
   in full to web content. For documents and terminal output, sections 6 and 7
   say which parts apply.
2. **Never claim conformance that was not tested.** "Meets WCAG 2.2 AA" is a
   claim about every success criterion on every page in scope. Automated checks
   alone cannot support it (section 9). Write what was done instead: "axe-core
   found no violations on the three checkout pages; keyboard pass done; no
   screen-reader pass". Basis and certainty follow
   [findings and evidence](findings-and-evidence.md), sections 2 and 3.
3. **Name a criterion by its number and name** when you cite one: "WCAG 2.2
   success criterion 1.4.3, Contrast (Minimum)".
4. **Read the project's `ACCESSIBILITY.md` before changing anything a person
   uses.** GitHub looks for it in `.github/`, then the repository root, then
   `docs/`, and an organization's `.github` repository can supply one for every
   repository that lacks its own. It states the project's target, priorities and
   known barriers.
5. **Keep it true.** When a change fixes a known barrier listed there, or adds
   one you cannot fix in the same change, update the list in the same change.
   Do not write or change the project's commitments, its target or its
   reporting route without the owner's ask: the file is a public promise.

## 4. Rules that hold on every surface

1. **Every non-text element has a text equivalent** that serves the same
   purpose: alt text for an image, a label for an icon-only control, a
   description for a diagram. Decorative images get an empty alternative, so a
   screen reader skips them. Charts and diagrams follow visualization section
   3, rule 10.
2. **Color never carries meaning alone.** Pair it with a word, a shape or a
   position. Visualization section 3, rule 12, says the same for visuals.
3. **Contrast:** 4.5:1 for text, 3:1 for large text (24 px, or 18.66 px bold),
   and 3:1 for the borders and icons a person needs to find a control or read
   its state. Visualization section 8 has a measured palette.
4. **Structure is real, not visual.** A heading is a heading element, a list is
   a list, a table of data has header cells. Headings go in order, without
   skipping a level.
5. **A link or a control says where it goes or what it does,** out of context:
   "Download the March invoice (PDF, 2 MB)", not "click here".
6. **Instructions do not rely on shape, size, position or sound alone:** not
   "press the round button on the right".
7. **Write plainly.** Written deliverables section 3, rule 6, applies to
   interface text as well.

## 5. Web interfaces and HTML

This covers application UI, components, HTML artifacts and static pages.

1. **Native elements first.** A `<button>` for an action, an `<a href>` for
   navigation, `<input>` with a `<label>` for a field. Add ARIA only where no
   native element does the job, and then give it the full keyboard behavior
   the ARIA Authoring Practices pattern describes. A `<div>` with a click
   handler is not a button.
2. **Every control has an accessible name, a role and a state** that assistive
   technology can read (WCAG 4.1.2).
3. **Everything works from the keyboard,** in an order that follows the
   reading order, with no trap (2.1.1, 2.1.2, 2.4.3). A dialog moves focus into
   itself, keeps it there while open, closes on Escape and returns focus to
   what opened it.
4. **Focus is always visible and never entirely hidden** behind a sticky
   header, a banner or a cookie notice (2.4.7, 2.4.11).
5. **Forms:** each field has a visible label tied to it; an error names the
   field, says how to fix it and is announced (3.3.1, 3.3.3); required fields
   are marked in text; nothing a person already entered in the same process is
   asked for again (3.3.7).
6. **Sign-in does not depend on a memory or puzzle test.** Allow paste and
   password managers (3.3.8).
7. **Targets are at least 24 by 24 CSS pixels,** or spaced so a 24-pixel circle
   around each does not overlap another (2.5.8). Anything done by dragging has
   a single-pointer alternative (2.5.7).
8. **Reflow and zoom:** usable at 320 CSS pixels wide without scrolling in two
   directions, and with text at 200% (1.4.10, 1.4.4). Do not disable zoom in
   the viewport tag.
9. **Motion:** nothing flashes more than three times a second (2.3.1).
   Anything that moves for more than five seconds can be paused (2.2.2).
   Honor `prefers-reduced-motion`. That last rule is above AA and is a house
   choice.
10. **The page has a language and a title** (`<html lang>`, a `<title>` that
    names the page), and landmarks: `<main>`, `<nav>`, `<header>`,
    `<footer>`.
11. **Status changes are announced** without moving focus, for example "Saved"
    or "3 results" (4.1.3).
12. **Time limits can be turned off, adjusted or extended** (2.2.1).

## 6. Documents

This covers Markdown, HTML exports, PDF and slides. Written deliverables governs
the document itself; these are the parts that decide whether a person can read
it with assistive technology.

1. **One top-level heading,** and the heading order follows the outline.
2. **Images carry alt text** that says what the image is there to show. An
   image of text is replaced by the text.
3. **A Mermaid diagram carries `accTitle` and `accDescr`.** Mermaid turns them
   into the rendered SVG's accessible title and description.
4. **A diagram drawn in text characters** (box drawing, ASCII arrows) is read
   by a screen reader as a run of symbols. Put a prose version next to it, or
   use a list or a Mermaid diagram with a description. A directory tree is the
   exception when its names are readable in order.
5. **Tables hold data, not layout,** with a header row. Avoid merged cells.
6. **Emoji are not labels.** If a symbol marks a status, the status is also a
   word.
7. **Code blocks name their language,** so a renderer and a reader know what
   follows.
8. **PDF:** where accessibility is promised, export tagged PDF and validate it
   (written deliverables, section 8).

## 7. Terminal output

This covers scripts and command-line tools. WCAG was not written for terminals,
so these are house rules built on its principles. Screen-reader users in a
terminal hear output line by line.

1. **Color never carries meaning alone.** Every status has its word: `error:`,
   `warning:`, `ok`.
2. **Honor `NO_COLOR`,** and emit no color or cursor control codes when output
   is not a terminal.
3. **Progress is not only a spinner** or a line redrawn in place. When output is
   not a terminal, print a line per step or none.
4. **Box drawing and emoji do not carry structure on their own.** Offer a
   plain or machine-readable form, such as `--json`, for anything tabular.
5. **Errors say what happened and what to do next,** in words, on standard
   error.

## 8. Audio and video

1. **Prerecorded video has captions,** and audio description where the picture
   carries information the soundtrack does not (1.2.2, 1.2.5).
2. **Audio alone has a transcript** (1.2.1).
3. **Nothing plays sound automatically** for more than three seconds without a
   control to stop it (1.4.2).

## 9. Testing

No single check is enough. Automated tools find only part of the barriers that
WCAG covers, mostly those a program can detect from markup. Whether a name
makes sense, whether a focus order is logical and whether alt text is right
take a person or an agent driving the interface.

1. **Automated:** run axe-core, Lighthouse's accessibility audit, pa11y or the
   project's own check against each changed page or component. Record the tool
   and its version.
2. **Keyboard pass:** complete each changed task with the keyboard alone. Note
   where focus goes and whether it can always be seen.
3. **Zoom and reflow:** 200% text, and a 320 CSS-pixel-wide viewport.
4. **Screen-reader pass:** complete the main task with VoiceOver on macOS or
   iOS, or NVDA on Windows. Note which pairing of screen reader and browser was
   used.
5. **Documents:** check the heading outline, the link text and each image's
   alt text in the rendered output, not the source.
6. **Terminal output:** run the command with `NO_COLOR=1` and piped to a file,
   and read what is left.

Report each check run and each check not run, and why. A full audit of a
running product is `review-product-ux`'s job; this section is what the author
checks before handing over.

## 10. Hard failures

Breaking any of these is a hard failure:

- A claim of conformance, or "accessible", with no testing behind it, or with
  only automated testing behind it.
- A check reported as run that was not run, including one a subagent or a tool
  said it ran and whose output you did not see.
- An interactive control that cannot be reached or used from the keyboard, or a
  keyboard trap.
- A form field with no label, or an icon-only control with no accessible name.
- An image or a diagram that carries information with no text equivalent.
- Meaning carried by color alone.
- Text below 4.5:1 contrast, or below 3:1 for large text.
- Zoom disabled in the viewport tag.
- At the deliverable tier, no keyboard pass or no screen-reader pass, unless
  the coverage section says why not and who will run it.

## 11. Working order

1. Settle the tier, who will use the work, the target (section 3) and whether
   the project has an `ACCESSIBILITY.md` or a differences file.
2. Build with native elements and real structure from the start. Retrofitting
   costs more than building it in.
3. Write the text equivalents, labels and error messages with the feature, not
   after it.
4. Run the checks in section 9 that the tier and surface ask for.
5. Check the hard failures.
6. Update the project's known barriers if the change fixed or added one.
7. Hand over with what was checked, what was not and any barrier left open.

## 12. What is measured and what is not

- **Sourced:**
  - The target and every numbered criterion are from WCAG 2.2, a W3C
    Recommendation (first published 5 Oct 2023).
  - "Native elements first" follows the first rule of ARIA use in the W3C's
    *Using ARIA*, and the keyboard patterns follow the ARIA Authoring Practices
    Guide.
  - `accTitle` and `accDescr` are Mermaid's own accessibility syntax.
  - `NO_COLOR` follows the convention published at no-color.org.
  - Where GitHub looks for `ACCESSIBILITY.md`, and the organization fallback,
    are from GitHub's documentation, "Adding an accessibility page to your
    repository", read 15 Dec 2026.
- **House choices:**
  - the three tiers and what each owes;
  - honoring `prefers-reduced-motion`, which is above AA;
  - the terminal rules, which WCAG does not define;
  - requiring a screen-reader pass at the deliverable tier;
  - treating a project's `ACCESSIBILITY.md` as a stated difference.
- **Tried on real work once:** on 20 Dec 2026, VoiceOver in Safari read six of
  this repository's pages as GitHub renders them, and the pass recorded the
  text spoken, not the audio
  ([#457](https://github.com/jamesernet/agent-harness/pull/457)). The owner
  counts that pass as the use on real work that adopted status requires
  ([#488](https://github.com/jamesernet/agent-harness/issues/488)).
  `ACCESSIBILITY.md` records what was read and what was found.
- **Still unverified:** everything that pass did not reach. The rules have not
  been tried against an agent's generated interface code, against command
  output, on audio, video, PDF or slides, or with a screen reader other than
  VoiceOver. No automated, keyboard or zoom check from section 9 has been run
  on real work. The contrast rule has not been checked on any image, and the
  alt text of this repository's two SVG diagrams has not been read through a
  screen reader.
- **Not built:** automated checks in this repository, such as a lint that
  every Mermaid diagram carries `accDescr`.
