#!/usr/bin/env bash
set -euo pipefail

# Sync intentionally public context into existing website repositories.
# This is separate from local adapter installation: missing consumer repos are
# skipped during a normal sync and are never created as side effects.
# Run this file as a command; source bin/lib/publish.sh for reusable definitions.
#
#   bin/publish-sync.sh           sync repositories that exist
#   bin/publish-sync.sh --check   report drift; missing repos fail
#
# Options, which combine with each other and with --check:
#
#   --consumer <name>  only the entries whose consumer root has this basename,
#                      e.g. docs.example
#   --root <path>      use <path> as that consumer's root, e.g. a worktree;
#                      needs --consumer, and must be a git work tree
#   --ref <git-ref>    read every source from that ref of this repository,
#                      e.g. a release tag, instead of the working tree
#
#   bin/publish-sync.sh --consumer docs.example \
#     --root ~/sites/docs-worktree --ref v0.18.0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load shared definitions; importing the library never runs a sync.
# shellcheck source=lib/publish.sh
source "$SCRIPT_DIR/lib/publish.sh"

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

load_publish_map
if [[ "${#SYNC_MAP[@]}" == 0 && -z "$CONSUMER" ]]; then
  echo "no publication destinations configured; nothing to sync or check."
  exit 0
fi

if [[ -n "$CONSUMER" ]]; then
  known="" found=0
  for entry in ${SYNC_MAP[@]+"${SYNC_MAP[@]}"}; do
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
  for entry in ${SYNC_MAP[@]+"${SYNC_MAP[@]}"}; do
    selected "$entry" || continue
    source_rel="${entry%%|*}"
    mode="$(git -C "$SRC" ls-tree "$REF" -- "$source_rel" | awk '{print $1}')"
    if [[ -n "$mode" && "$mode" != 100644 && "$mode" != 100755 ]]; then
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

# Resolve selected consumer roots before writes, so aliases and --root cannot
# make two different sources overwrite the same destination.
checked=()
for entry in ${SYNC_MAP[@]+"${SYNC_MAP[@]}"}; do
  selected "$entry" || continue
  IFS='|' read -r source_rel repo_root target_rel <<<"$entry"
  if ! publish_contained_path "$src_root" "$source_rel" || [[ ! -f "$src_root/$source_rel" ]] ||
    { [[ -z "$REF" ]] && ! git --literal-pathspecs -C "$SRC" ls-files --error-unmatch -- "$source_rel" >/dev/null 2>&1; }; then
    echo "publication source is not a tracked regular file within the harness: $source_rel" >&2
    exit 2
  fi
  repo_root="${ROOT:-$repo_root}"
  git -C "$repo_root" rev-parse --show-toplevel >/dev/null 2>&1 || continue
  repo_root="$(cd "$repo_root" && pwd -P)"
  if ! publish_contained_path "$repo_root" "$target_rel"; then
    echo "publication target traverses a symlink, Git metadata or a non-directory parent: $target_rel" >&2
    exit 2
  fi
  dest="${repo_root%/}/$target_rel"
  # A portable map cannot depend on ASCII case-distinct paths.
  dest_key="$(printf '%s' "$dest" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  for git_metadata_option in --git-dir --git-common-dir; do
    git_metadata_dir="$(git -C "$repo_root" rev-parse "$git_metadata_option")"
    case "$git_metadata_dir" in
      /*) ;;
      *) git_metadata_dir="$repo_root/$git_metadata_dir" ;;
    esac
    git_metadata_dir="$(cd "$git_metadata_dir" && pwd -P)"
    git_metadata_key="$(printf '%s' "${git_metadata_dir%/}" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    if [[ "$dest_key" == "$git_metadata_key" || "$dest_key" == "$git_metadata_key/"* ]]; then
      echo "publication target traverses Git metadata: $target_rel" >&2
      exit 2
    fi
  done
  if [[ -e "$dest" && ! -f "$dest" ]]; then
    echo "publication target is not a regular file: $dest" >&2
    exit 2
  fi
  for prior in ${checked[@]+"${checked[@]}"}; do
    prior_dest="${prior#*|}"
    if [[ ("$prior_dest" == "$dest_key" && "${prior%%|*}" != "$source_rel") ||
      "$prior_dest" == "$dest_key/"* || "$dest_key" == "$prior_dest/"* ]]; then
      echo "conflicting publication destination: $dest" >&2
      exit 2
    fi
  done
  checked+=("$source_rel|$dest_key")
done

result=0
for entry in ${SYNC_MAP[@]+"${SYNC_MAP[@]}"}; do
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
