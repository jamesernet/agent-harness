#!/usr/bin/env bash
set -euo pipefail

# Where this repository names its owner, enumerated so the list cannot rot.
#
# The repository is public and fork-and-edit. The cost of forking is not that a
# personal identifier appears in the code; it is that nobody can say which of
# those appearances a fork must change, which it may leave, and which one it
# must NOT touch. #55 wrote that list down by hand and it was wrong within two
# months: seven files had gained the identifier that the issue did not name.
#
# So the list is a test. Every tracked file carrying the identifier is listed
# below with what the appearance is for. A file that gains it fails the test
# (the list has rotted forward); a listed file that no longer carries it fails
# too (rotted backward). Either way the fix is to edit THIS file and say why,
# which is the one moment the question "should a fork change this?" gets asked.
#
# The one entry that matters most is bin/lib/skills.sh: LLMCTX_SKILL_MANAGED_BY
# is a protocol identifier compared for equality by every installed copy, and
# changing it de-owns every managed skill on the machine. ADR-001 (issue #21).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

fail() {
  echo "forkability test failed: $*" >&2
  exit 1
}

IDENTIFIER="jamesernet"

# path                                                      what the appearance is, and what a fork does with it
allow=(
  "AGENTS.md"                                                     # ADR links into this repository's issue tracker: a fork retargets or drops them
  "agents/README.md"                                              # #532 decision citation: a fork keeps the public rationale or substitutes its own decision record
  "CONTRIBUTING.md"                                               # ADR link for the script-naming exceptions: a fork retargets or drops it
  "README.md"                                                     # clone URL, ADR links, and the explanation of the frozen marker: a fork edits the URLs, keeps the explanation
  "SECURITY.md"                                                   # security contact: a fork replaces it
  "LICENSING.md"                                                  # names the owner of brand/: a fork replaces it with its own owner
  "docs/agentic-operating-principles.md"                          # links to the issues that track a declared rule or roadmap item, and to knowledge pages: a fork retargets or drops them
  "docs/operations.md"                                            # moved ADR links, publication examples and frozen-marker explanation: a fork retargets URLs/examples and keeps protocol identifiers
  "docs/publication-boundary.md"                                  # repository-specific branch-protection evidence: a fork replaces the link and records its own settings
  "bin/build-adapters.sh"                                         # GEN_NOTE is editable attribution; the llmctx-hook marker is an ownership protocol: a compatible fork preserves it
  "bin/claude-hooks/environment-notice.sh"                        # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/claude-hooks/irreversible-gate.sh"                         # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/codex-hooks/codex-gate.sh"                                 # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/gemini-hooks/gemini-gate.sh"                               # llmctx-hook source marker: preserve if promoting render-only hooks to managed installation
  "bin/gemini-hooks/environment-notice.sh"                        # llmctx-hook source marker: preserve if promoting render-only hooks to managed installation
  "bin/git-hooks/pre-commit"                                      # the hook header names its source repository: a fork renames it
  "bin/install-git-hooks.sh"                                      # the default REPOS list: a fork replaces it (the llmctx.repo registry is the per-machine way)
  "bin/lib/context-policy.sh"                                     # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/lib/context-session.sh"                                    # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/lib/policy.sh"                                             # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/lib/skills.sh"                                             # LLMCTX_SKILL_MANAGED_BY -- a fork must NOT change this; see the comment on the line and ADR-001
  "bin/lib/target.sh"                                             # llmctx-hook ownership marker: preserve for compatible upgrades; changing it requires explicit ownership migration
  "bin/lib/publish.sh"                                            # SYNC_MAP consumer roots and ADR link: a fork replaces/empties the map and retargets the link
  "bin/publish-sync.sh"                                           # CLI example names a default consumer: a fork edits the example
  "docs/command-execution.md"                                     # upstream parser/workstation issue references: a fork keeps provenance or replaces its tracking
  "skills/README.md"                                              # clone URL: a fork edits it
  "skills/review-shopify-storefront/scripts/storefront-prices.sh" # the User-Agent names the repository: a fork renames it
  "skills/tech-due-diligence/SKILL.md"                            # points at the owner's website repository for playbook templates: a fork edits or drops it
  "rules/git-workflow.md"                                         # public squash-stack reproduction citation: a fork may keep it or substitute its own evidence
  "standards/README.md"                                           # links to the issues that track candidate standards: a fork retargets or drops them
  "standards/accessibility.md"                                    # public evidence for the screen-reader pass recorded as its first use on real work: a fork keeps the citation or substitutes its own evidence
  "standards/written-deliverables.md"                             # public evidence for the upstream trial and owner calibration: a fork keeps the citations or substitutes its own evidence
  "targets/cloudflare-pages.conf"                                 # "modelled on" note: a fork may leave it
  "templates/prompts/worked-examples.md"                          # historical public harness cases: a fork keeps their source citations or substitutes its own examples
  "templates/teams/opinion-gallery/src/opinion_gallery/feeds.py"  # the feed reader's User-Agent names the repository: a fork renames it
  "tests/forkability-test.sh"                                     # this file
  "tests/fixtures/queue-overlap/510-published-stack.json"         # immutable upstream historical replay and evidence provenance: a fork keeps these identifiers with the fixture, or replaces the complete historical case
  "tests/queue-overlap-test.sh"                                   # repository identity in the historical replay: a fork keeps it aligned with the upstream fixture, or updates both for a replacement case
  "tests/git-hook-test.sh"                                        # asserts the default REPOS entry is skipped when absent: changes with bin/install-git-hooks.sh
  "tests/agents-install-test.sh"                                  # asserts the frozen marker value: must NOT change
  "tests/skills-adoption-test.sh"                                 # asserts frozen marker, keep aligned
  "tests/skills-install-test.sh"                                  # asserts the frozen marker value: must NOT change
)

expected="$(printf '%s\n' "${allow[@]}" | sort)"
# docs/knowledge/ is excluded as a directory, not listed file by file: every
# concept there cites its sources as URLs into this repository at one commit, so
# every file carries the identifier for the same reason. A fork re-pins those
# URLs to its own repository, or drops the library.
actual="$(git -C "$SRC" grep -l -- "$IDENTIFIER" -- . ':(exclude)vendor' ':(exclude)docs/knowledge' | sort)"

# Sites the list does not know about: the list has rotted forward.
unlisted="$(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual"))"
[[ -z "$unlisted" ]] ||
  fail "files carry \"$IDENTIFIER\" but are not listed in tests/forkability-test.sh -- add each with what the appearance is for:
$unlisted"

# Listed sites that no longer carry it: the list has rotted backward.
stale="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual"))"
[[ -z "$stale" ]] ||
  fail "files are listed in tests/forkability-test.sh but no longer carry \"$IDENTIFIER\" -- remove them:
$stale"

# The entry that matters most is pinned by value, not only by presence.
grep -q 'LLMCTX_SKILL_MANAGED_BY="jamesernet/llm-context"' "$SRC/bin/lib/skills.sh" ||
  fail "LLMCTX_SKILL_MANAGED_BY has changed; see ADR-001 (#21) before touching it"

echo "forkability tests: passed"
