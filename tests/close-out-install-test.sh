#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-close-out-install.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"
"$SRC/bin/skills-install.sh" --bundle core >/dev/null
for provider in claude codex; do
  installed="$HOME/.$provider/skills/close-out"
  cmp "$SRC/skills/close-out/SKILL.md" "$installed/SKILL.md"
  # Codex does not read disable-model-invocation: a slash-only skill is hidden
  # from the model there only by its agents/openai.yaml, so that file has to
  # arrive with every one of the nine, in both providers' copies.
  for skill in close-out grab handoff improve-codebase-architecture review-merge-queue \
    setup-skills start-a-session to-issues triage; do
    sidecar="$HOME/.$provider/skills/$skill/agents/openai.yaml"
    cmp "$SRC/skills/$skill/agents/openai.yaml" "$sidecar"
    grep -q '^  allow_implicit_invocation: false$' "$sidecar"
  done
  [[ -f "$installed/.llmctx-managed.json" ]]
  [[ -f "$HOME/.$provider/skills/handoff/SKILL.md" ]]
  [[ -f "$HOME/.$provider/skills/start-a-session/SKILL.md" ]]
done
echo "close-out core-bundle delivery and invocation metadata: passed"
