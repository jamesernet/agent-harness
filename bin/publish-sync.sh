#!/usr/bin/env bash
set -euo pipefail

# Sync intentionally public context into existing website repositories.
# This is separate from local adapter installation: missing consumer repos are
# skipped during a normal sync and are never created as side effects.
#
#   bin/publish-sync.sh           sync repositories that exist
#   bin/publish-sync.sh --check   report drift; missing repos fail
#
# Options, which combine with each other and with --check:
#
#   --consumer <name>  only the entries whose consumer root has this basename,
#                      e.g. jamesernet.com
#   --root <path>      use <path> as that consumer's root, e.g. a worktree;
#                      needs --consumer, and must be a git work tree
#   --ref <git-ref>    read every source from that ref of this repository,
#                      e.g. a release tag, instead of the working tree
#
#   bin/publish-sync.sh --consumer jamesernet.com \
#     --root ~/repos/github.com/emergentlabs/jamesernet.com-worktrees/<slug> --ref v0.18.0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# The GitHub org is emergent-possibilities, but both machines deliberately use
# the stable local brand path ~/repos/github.com/emergentlabs/. Git remotes own
# the org mapping; publication, Git includeIf rules, and other path-based tools
# need the local path to remain consistent across machines.
#
# source | consumer repo root | target path relative to consumer root
SYNC_MAP=(
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|docs/knowledge/profile/about-me.md"
  "brand/voice-and-style.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|docs/knowledge/principles/voice-and-style.md"
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/emergentlabs.xyz|docs/context/about-me.md"
  "brand/voice-and-style.md|$HOME/repos/github.com/emergentlabs/emergentlabs.xyz|docs/context/voice-and-style.md"
  "brand/about-me.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/personal-context.md"
  "brand/voice-and-style.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/voice-and-style.md"
  "rules/behavioral-guidelines.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-behavioral.md"
  "rules/communication-style.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-communication.md"
  "rules/handoff-and-briefs.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agent-rules-handoff.md"
  "docs/agentic-operating-principles.md|$HOME/repos/github.com/emergentlabs/jamesernet.com|lib/agentic-operating-principles.md"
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

# Sourcing this file exposes marker_line and sync_block without running a sync,
# which is what tests/publish-sync-test.sh drives.
if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
  return 0
fi

usage() {
  echo "usage: $0 [--check] [--consumer <name> [--root <path>]] [--ref <git-ref>]" >&2
  exit 2
}

consumer_name() {
  local repo_root
  IFS='|' read -r _ repo_root _ <<<"$1"
  basename "$repo_root"
}

MODE=sync
CONSUMER=""
ROOT=""
REF=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    sync) MODE=sync ;;
    --check) MODE=--check ;;
    --consumer | --root | --ref)
      [[ $# -ge 2 && -n "$2" ]] || usage
      case "$1" in
        --consumer) CONSUMER="$2" ;;
        --root) ROOT="$2" ;;
        --ref) REF="$2" ;;
      esac
      shift
      ;;
    *) usage ;;
  esac
  shift
done

if [[ -n "$ROOT" && -z "$CONSUMER" ]]; then
  echo "--root needs --consumer: it replaces one consumer's root" >&2
  exit 2
fi

if [[ -n "$CONSUMER" ]]; then
  known="" found=0
  for entry in "${SYNC_MAP[@]}"; do
    name="$(consumer_name "$entry")"
    [[ "$name" == "$CONSUMER" ]] && found=1
    [[ " $known " == *" $name "* ]] || known="${known:+$known }$name"
  done
  if [[ "$found" == 0 ]]; then
    echo "unknown consumer: $CONSUMER (known: $known)" >&2
    exit 2
  fi
fi

if [[ -n "$ROOT" ]] && ! git -C "$ROOT" rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "--root is not a git work tree: $ROOT" >&2
  exit 2
fi

if [[ -n "$REF" ]]; then
  if ! git -C "$SRC" rev-parse --verify --quiet "$REF^{commit}" >/dev/null; then
    echo "--ref does not resolve in $SRC: $REF" >&2
    exit 2
  fi
  ref_dir="$(mktemp -d "${TMPDIR:-/tmp}/publish-sync-ref.XXXXXX")"
  trap 'rm -rf "$ref_dir"' EXIT
fi

selected() {
  [[ -z "$CONSUMER" || "$(consumer_name "$1")" == "$CONSUMER" ]]
}

# With --ref, every selected source is read before anything is written. A
# source missing at the ref fails the whole run: syncing the rest would leave
# the consumer matching no release. So does a source that is not a regular
# file, because git show prints a symlink's target, not the file it names.
src_root="$SRC"
if [[ -n "$REF" ]]; then
  src_root="$ref_dir"
  ref_failed=0
  for entry in "${SYNC_MAP[@]}"; do
    selected "$entry" || continue
    source_rel="${entry%%|*}"
    mode="$(git -C "$SRC" ls-tree "$REF" -- "$source_rel" | awk '{print $1}')"
    if [[ -n "$mode" && "$mode" != 100644 ]]; then
      echo "not a regular file at $REF: $source_rel (mode $mode)" >&2
      ref_failed=1
      continue
    fi
    mkdir -p "$ref_dir/$(dirname "$source_rel")"
    if [[ -z "$mode" ]] || ! git -C "$SRC" show "$REF:$source_rel" >"$ref_dir/$source_rel" 2>/dev/null; then
      echo "missing source at $REF: $source_rel" >&2
      ref_failed=1
    fi
  done
  if [[ "$ref_failed" != 0 ]]; then
    echo "nothing was synced or checked from $REF." >&2
    exit 1
  fi
fi

result=0
for entry in "${SYNC_MAP[@]}"; do
  selected "$entry" || continue
  IFS='|' read -r source_rel repo_root target_rel <<<"$entry"
  repo_root="${ROOT:-$repo_root}"
  src="$src_root/$source_rel"
  dest="$repo_root/$target_rel"

  if ! git -C "$repo_root" rev-parse --show-toplevel >/dev/null 2>&1; then
    if [[ "$MODE" == "--check" ]]; then
      echo "missing consumer repo: $repo_root" >&2
      result=1
    else
      echo "skipped: $repo_root (not cloned)"
    fi
    continue
  fi

  if [[ "$MODE" == "--check" ]]; then
    if [[ ! -f "$dest" ]] || ! diff <(extract_block "$dest") "$src" >/dev/null 2>&1; then
      echo "drift: $dest"
      result=1
    fi
  else
    sync_block "$source_rel" "$src" "$dest"
    echo "synced: $source_rel -> $dest"
  fi
done

if [[ "$result" -ne 0 ]]; then
  echo "published context is out of sync." >&2
  exit 1
fi

if [[ "$MODE" == "--check" ]]; then
  echo "all published context is in sync."
fi
