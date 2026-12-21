# Accessibility

This repository aims for its documentation, its command output and the work its
agents produce to be usable by people who use a screen reader, a keyboard alone,
magnification or a high-contrast setting. Where WCAG applies, the target is
WCAG 2.2 level AA.

That is a goal, not a conformance claim. Nothing here has been audited against
WCAG. One screen-reader pass has covered six pages. It is described below,
followed by the known barriers.

## What this repository ships

The parts a person reads or uses:

- **Documentation:** Markdown read on GitHub or in an editor, including
  Mermaid and text-character diagrams, and two SVG diagrams in
  `docs/knowledge/agents/`. Each SVG has a `<title>` and a `<desc>`, and its
  embedding Markdown gives alt text.
- **Command output:** the shell scripts under `bin/`, read in a terminal.
- **Instructions for agents:** rules, standards and skills. These shape what
  agents build for other people, so the
  [accessibility standard](standards/accessibility.md) tells an agent what to
  build and how to check it.
- **Templates:** starters copied into other projects. The opinion-gallery
  template writes Markdown drafts; it has no web interface.

The repository has no web interface of its own.

## Supported environments

- GitHub's rendering of Markdown and Mermaid, in a current browser.
- macOS and Linux terminals, the same platforms the scripts support.
- Screen readers: VoiceOver on macOS 27.2 with Safari 27.2, on the six pages
  named under Screen-reader pass. NVDA, JAWS and Orca have not been tried.

## Screen-reader pass

On 20 Dec 2026, VoiceOver read six pages as GitHub renders them: this file,
the [accessibility standard](standards/accessibility.md), the README, the
standards index, the audit-metadata decision tree and the domain-modeling
skill. A script moved the
VoiceOver cursor by heading, link, list item and table cell, and recorded the
text VoiceOver spoke at each stop. It recorded that text, not the audio, so
how VoiceOver pronounces symbols was not checked.

What it found:

- **Headings:** each page's outline reads as one level-1 heading, then its
  level-2 sections in order, with the README's two level-3 headings under
  their section.
- **Lists:** the length and position of each list are announced ("list 5
  items", "1 of 5"), and a nested list as "level 2". The decision tree's
  branches read as plain text, with no symbols in front of them.
- **Tables:** the standards index is announced as "table 3 columns, 5 rows",
  and each cell is read with its column header.
- **Mermaid:** the README diagram's `accTitle` and `accDescr` are read as its
  name and description. Its nodes are announced only as "image", so the
  description carries the content.
- **Links:** every link in this file names its target.
- **Directory trees:** a code block is read as one item, with the
  box-drawing characters in its text.

## Known barriers

None are known.

The directory trees in the domain-modeling, setup-skills and triage skills are
still drawn with box-drawing characters. VoiceOver read the domain-modeling
trees as single blocks with those characters in their text; the others render
the same way. Text before each tree names every file and folder in it, so a
reader does not need the tree itself.

Every Mermaid diagram in the tree has an `accTitle` and an `accDescr`. One
other diagram is drawn in text characters, the data flow in
`docs/publication-boundary.md`, and a paragraph before it says the same in
prose. The audit-metadata decision tree, once drawn that way, is now written
as nested lists.

Not yet checked:

- pages other than the six above, and screen readers other than VoiceOver;
- whether command output reads well with a screen reader;
- color: a search found no color codes in the `bin/` scripts, but their output
  has not been read through a screen reader;
- the alt text of the two SVG diagrams is long, 483 and 592 characters, and
  has not been read through a screen reader;
- colour contrast in the SVG diagrams has not been checked.

## Contributor expectations

- Follow the [accessibility standard](standards/accessibility.md) for anything
  a person reads or uses.
- Give every new Mermaid diagram an `accTitle` and an `accDescr`, and every
  image alt text.
- Introduce a directory tree with text that names every file and folder in it,
  and open its code block as `text`. The
  [accessibility standard](standards/accessibility.md) lets a tree stand alone
  when its names read in order; this repository asks for more.
- Do not let color, an emoji or a symbol carry meaning alone, in documentation
  or in terminal output.
- A change that fixes a barrier listed above removes it from the list. A change
  that adds one it cannot fix adds it.

## Reporting a barrier

Open an issue in this repository with a title that starts "Accessibility:".
Say what you were trying to do, what got in the way, and which assistive
technology, browser or terminal you used. The maintainer labels it `bug`.
If you cannot use Issues, use the contact route in [SECURITY.md](SECURITY.md).

A barrier that is also a security problem, such as unsafe agent instructions,
goes through the private process in [SECURITY.md](SECURITY.md) instead.

## Ownership and maintenance

The repository maintainer owns this page. A change to the target or the
reporting route needs the maintainer's approval.

Last reviewed: 20 Dec 2026.

## About this file

GitHub shows an `ACCESSIBILITY.md` on the repository overview. The sections
here follow GitHub's
[guidance for an accessibility page](https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/adding-an-accessibility-page-to-your-repository).
The [open ACCESSIBILITY.md format](https://github.com/mgifford/ACCESSIBILITY.md)
inspired the idea of agents reading this file before they build anything
people use.
