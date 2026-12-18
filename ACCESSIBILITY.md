# Accessibility

This repository aims for its documentation, its command output and the work its
agents produce to be usable by people who use a screen reader, a keyboard alone,
magnification or a high-contrast setting. Where WCAG applies, the target is
WCAG 2.2 level AA.

That is a goal, not a conformance claim. Nothing here has been tested against
WCAG with assistive technology, and the barriers known so far are listed below.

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
- Screen readers: not yet tested with any.

## Known barriers

These were found by searching the tree on 15 Dec 2026, not by testing with a
screen reader:

- **The audit-metadata decision tree**
  (`skills/audit-metadata/references/decision-tree.md`) is written as text
  trees, with branch characters and long arrow runs in front of each branch.
  Its words carry the content, but a screen reader reads the symbols too.
  It has not yet been rewritten as nested lists.
- **Directory trees in several skill files** use the same characters. Their
  names still read in order, so they are a lesser problem.

Every Mermaid diagram in the tree has an `accTitle` and an `accDescr`, and
no other diagram is drawn in box-drawing characters.

Not yet checked:

- whether every heading outline and table renders accessibly on GitHub;
- whether command output reads well with a screen reader;
- color: a search found no color codes in the `bin/` scripts, but their output
  has not been read through a screen reader;
- the alt text of the two SVG diagrams is long, 480 and 590 characters, and
  has not been read through a screen reader;
- colour contrast in the SVG diagrams has not been checked.

## Contributor expectations

- Follow the [accessibility standard](standards/accessibility.md) for anything
  a person reads or uses.
- Give every new Mermaid diagram an `accTitle` and an `accDescr`, and every
  image alt text.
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

Last reviewed: 17 Dec 2026.

## About this file

GitHub shows an `ACCESSIBILITY.md` on the repository overview. The sections
here follow GitHub's
[guidance for an accessibility page](https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/adding-an-accessibility-page-to-your-repository).
The [open ACCESSIBILITY.md format](https://github.com/mgifford/ACCESSIBILITY.md)
inspired the idea of agents reading this file before they build anything
people use.
