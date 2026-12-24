# shellcheck shell=bash

# Shared publication definitions. Importing this library does not sync files.
# The executable owns argument parsing and calls these helpers explicitly.

# The GitHub org is emergent-possibilities, but both machines deliberately use
# the stable local brand path ~/repos/github.com/emergentlabs/. Git remotes own
# the org mapping; publication, Git includeIf rules, and other path-based tools
# need the local path to remain consistent across machines.
#
# source | consumer repo root | target path relative to consumer root
# shellcheck disable=SC2034 # read by the executable and fixture tests
# Jamesernet owns its author/site voice. Only the organization voice is
# published from brand/voice-and-style.md, to the Emergent Labs consumer.
SYNC_MAP=(
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|docs/knowledge/profile/about-me.md"
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/emergentlabs.xyz|docs/context/about-me.md"
  "brand/voice-and-style.md|$HOME/repos/github.com/emergentlabs/emergentlabs.xyz|docs/context/voice-and-style.md"
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/personal-context.md"
  "rules/behavioral-guidelines.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-behavioral.md"
  "rules/communication-style.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-communication.md"
  "rules/handoff-and-briefs.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-handoff.md"
  "rules/session-messages.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-session-messages.md"
  "rules/subagent-models.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-subagent-models.md"
  "docs/agentic-operating-principles.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agentic-operating-principles.md"
  "standards/written-deliverables.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/written-deliverables.md"
  "standards/findings-and-evidence.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/findings-and-evidence.md"
  "standards/security.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/security.md"
)

extract_block() {
  awk '/llmctx:begin/{f=1;next} /llmctx:end/{f=0} f' "$1"
}

# The marker has ONE definition, used whether the destination already has one
# or not. It used to exist only on the creation path: a destination that already
# carried a marker had that line reprinted verbatim, so the marker was
# write-once and the tool that owns it could never correct it. ADR-001
# (https://github.com/jamesernet/agent-harness/issues/21) renamed
# the repository and expected one resync to update every mirror's marker; it
# would not have, because of this. The marker now follows the source.
marker_line() {
  printf '<!-- llmctx:begin — synced from agent-harness/%s; edit there, then run bin/llmctx publish sync. Do not edit between these markers. -->' "$1"
}

sync_block() {
  local source_rel="$1" src="$2" dest="$3" dest_dir tmp marker
  dest_dir="$(dirname "$dest")"
  mkdir -p "$dest_dir"
  marker="$(marker_line "$source_rel")"
  tmp="$(mktemp "$dest_dir/.llmctx-publish.XXXXXX")"
  # shellcheck disable=SC2064 # expand $tmp now, not at trap time
  trap "rm -f '$tmp'" RETURN

  if grep -q "llmctx:begin" "$dest" 2>/dev/null; then
    awk -v srcfile="$src" -v marker="$marker" '
      function emit(){ while ((getline l < srcfile) > 0) print l; close(srcfile) }
      /llmctx:begin/ { print marker; emit(); inblk=1; next }
      /llmctx:end/   { inblk=0; print; next }
      !inblk { print }
    ' "$dest" >"$tmp"
  else
    {
      printf '%s\n' "$marker"
      cat "$src"
      echo "<!-- llmctx:end -->"
    } >"$tmp"
  fi

  mv "$tmp" "$dest"
}
