#!/usr/bin/env bash
set -euo pipefail

# Managed role definitions: canonical Markdown for Claude, rendered TOML for Codex.
#
# Same ownership contract as skills, adapted to single files. A skill is a
# directory and carries its marker inside; an agent is one file, so the marker
# is a sidecar manifest per target directory, .llmctx-managed.json, listing the
# files this installer owns and their content hashes. A file not in the
# manifest is somebody else's and is never touched; a managed file is updated,
# or pruned when its source is gone; a source name colliding with an unmanaged
# file is a conflict, reported and left alone.
#
# Codex receives reviewer and scout, rendered from the same instruction bodies.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=bin/lib/skills.sh
source "$SCRIPT_DIR/lib/skills.sh"
# shellcheck source=bin/lib/accounts.sh
source "$SCRIPT_DIR/lib/accounts.sh"
# shellcheck source=bin/lib/agents.sh
source "$SCRIPT_DIR/lib/agents.sh"

mode=copy
account=""
provider=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --dev)
      mode=dev
      shift
      ;;
    --provider)
      [[ "$#" -ge 2 ]] || {
        echo "error: --provider needs claude or codex" >&2
        exit 2
      }
      provider="$2"
      shift 2
      ;;
    --provider=*)
      provider="${1#--provider=}"
      shift
      ;;
    --account)
      account="${2:-}"
      shift 2
      ;;
    --account=*)
      account="${1#--account=}"
      shift
      ;;
    *)
      echo "usage: agent-harness agents install [--dev] [--provider claude|codex] [--account <name>]" >&2
      exit 2
      ;;
  esac
done

case "$provider" in
  "" | claude | codex) ;;
  *)
    echo "error: provider must be claude or codex" >&2
    exit 2
    ;;
esac

command -v jq >/dev/null 2>&1 || {
  echo "error: jq is required to install managed agents" >&2
  exit 1
}
if ! command -v shasum >/dev/null 2>&1 && ! command -v sha256sum >/dev/null 2>&1; then
  echo "error: shasum or sha256sum is required to install managed agents" >&2
  exit 1
fi

source_revision="unknown"
source_version="unknown"
if git -C "$SRC" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  source_revision="$(git -C "$SRC" rev-parse HEAD 2>/dev/null || echo unknown)"
  source_version="$(git -C "$SRC" describe --tags --exact-match HEAD 2>/dev/null || true)"
  [[ -n "$source_version" ]] || source_version="${source_revision:0:12}"
  if [[ -n "$(git -C "$SRC" status --porcelain --untracked-files=normal 2>/dev/null)" ]]; then
    source_version="$source_version-dirty"
  fi
fi

# Nothing to ship is not an error: a release without agents/ simply manages
# none, and prunes whatever an earlier release installed.
providers="${provider:-claude}"
# Keep the existing --account spelling Claude-only; a normal install covers
# both providers, and --provider codex selects a Codex account explicitly.
[[ -n "$provider" || -n "$account" ]] || providers="claude codex"
targets=() target_providers=() target_accounts=()
for selected_provider in $providers; do
  accounts="$(llmctx_accounts_selected "$account" "$selected_provider")" || exit 1
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    targets+=("$account_dir/agents")
    target_providers+=("$selected_provider")
    target_accounts+=("$account_name")
  done <<<"$accounts"
done

work="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-agent-install.XXXXXX")"
staged=""
trap 'rm -rf "$work"; [[ -z "$staged" ]] || rm -f "$staged"' EXIT
# Validate account registries and render every source before changing a target.
for selected_provider in $providers; do
  llmctx_agent_names "$SRC" "$selected_provider" >"$work/names-$selected_provider"
  if [[ "$selected_provider" == codex ]]; then
    mkdir -p "$work/codex"
    while IFS= read -r name; do
      llmctx_agent_render codex "$SRC/agents/$name.md" >"$work/codex/$name.toml" || {
        echo "error: cannot render Codex role $name; no accounts were changed" >&2
        exit 1
      }
    done <"$work/names-codex"
  fi
done

failures=0
for i in "${!targets[@]}"; do
  target="${targets[$i]}"
  target_provider="${target_providers[$i]}"
  account_name="${target_accounts[$i]}"
  source_names="$work/names-$target_provider"
  extension=md target_mode="$mode"
  if [[ "$target_provider" == codex ]]; then
    extension=toml
    target_mode=copy
  fi
  echo "account: $target_provider/$account_name ($target_mode)"
  manifest="$target/$LLMCTX_SKILL_MARKER_NAME"
  mkdir -p "$target"
  # An unreadable manifest is a hard stop for this account, not an empty one.
  # Treating it as {} made every managed file a conflict AND rewrote the
  # manifest with no entries, so one truncated write de-owned the whole set
  # permanently; repairing the JSON afterwards could not undo it.
  current='{}'
  if [[ -f "$manifest" ]]; then
    if ! current="$(jq -ce --arg owner "$LLMCTX_SKILL_MANAGED_BY" '
      select(type == "object" and .schemaVersion == 1 and .managedBy == $owner)
      | .agents | select(type == "object")' "$manifest" 2>/dev/null)"; then
      echo "error: $manifest is not valid agent-harness ownership metadata; fix or remove it, nothing in $target was touched" >&2
      failures=$((failures + 1))
      continue
    fi
  fi
  next='{}'
  account_failures=0

  # Reject ownership conflicts before pruning or installing any role in this account.
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    destination="$target/$name.$extension"
    managed=0
    jq -e --arg n "$name" 'has($n)' <<<"$current" >/dev/null 2>&1 && managed=1
    if [[ "$target_provider" == claude && -L "$destination" ]]; then
      case "$(readlink "$destination")" in
        "$SRC"/agents/*) managed=1 ;;
      esac
    fi
    if [[ -e "$destination" || -L "$destination" ]] && [[ "$managed" -eq 0 ]]; then
      echo "conflict: $destination is not managed by agent-harness" >&2
      failures=$((failures + 1))
      account_failures=$((account_failures + 1))
      continue
    fi
  done <"$source_names"
  if [[ "$account_failures" -gt 0 ]]; then
    echo "manifest left unchanged for $target ($account_failures conflict(s))" >&2
    continue
  fi

  # Prune managed files whose source is gone — unless the file no longer
  # matches the hash this installer recorded, in which case someone edited it
  # and it is theirs now. It stays, un-owned, with a warning.
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    grep -Fxq "$name" "$source_names" && continue
    retired="$target/$name.$extension"
    if [[ -L "$retired" ]]; then
      rm -f "$retired"
      echo "pruned: $retired"
    elif [[ -f "$retired" ]]; then
      recorded="$(jq -r --arg n "$name" '.[$n].contentHash // ""' <<<"$current")"
      if [[ -n "$recorded" && "$(llmctx_skill_hash_file "$retired")" != "$recorded" ]]; then
        echo "warning: $retired was edited after install; its source is retired, so it is left in place and no longer managed" >&2
      else
        rm -f "$retired"
        echo "pruned: $retired"
      fi
    fi
  done < <(jq -r 'keys[]' <<<"$current")

  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    source_file="$SRC/agents/$name.md"
    [[ "$target_provider" != codex ]] || source_file="$work/codex/$name.toml"
    destination="$target/$name.$extension"
    content_hash="$(llmctx_skill_hash_file "$source_file")"
    if [[ "$target_mode" == dev ]]; then
      rm -f "$destination"
      ln -s "$source_file" "$destination"
      echo "linked: $destination"
    else
      if [[ -L "$destination" ]]; then
        rm -f "$destination"
      fi
      if [[ -f "$destination" ]] && [[ "$(llmctx_skill_hash_file "$destination")" == "$content_hash" ]]; then
        echo "current: $destination"
      else
        staged="$(mktemp "$target/.llmctx-agent.XXXXXX")"
        if ! cp "$source_file" "$staged" || ! chmod 0644 "$staged" || ! mv "$staged" "$destination"; then
          rm -f "$staged"
          staged=""
          failures=$((failures + 1))
          account_failures=$((account_failures + 1))
          continue
        fi
        staged=""
        if [[ -n "$(jq -r --arg n "$name" '.[$n] // empty' <<<"$current")" ]]; then
          echo "updated: $destination ($source_version)"
        else
          echo "installed: $destination ($source_version)"
        fi
      fi
    fi
    next="$(jq -c --arg n "$name" --arg h "$content_hash" '.[$n] = {contentHash: $h}' <<<"$next")"
  done <"$source_names"

  # A conflict leaves this account's manifest exactly as it was: rewriting it
  # from the partial pass would record the files that did install and forget
  # the ones that did not, which is how an owned file turns into a conflict on
  # the next run.
  if [[ "$account_failures" -gt 0 ]]; then
    echo "manifest left unchanged for $target ($account_failures conflict(s))" >&2
    continue
  fi
  jq -n \
    --arg managed_by "$LLMCTX_SKILL_MANAGED_BY" \
    --arg mode "$target_mode" \
    --arg source_revision "$source_revision" \
    --arg source_version "$source_version" \
    --argjson agents "$next" \
    '{schemaVersion:1,managedBy:$managed_by,mode:$mode,sourceRevision:$source_revision,sourceVersion:$source_version,agents:$agents}' \
    >"$manifest"
done

[[ "$failures" -eq 0 ]] || {
  echo "agent installation completed with $failures conflict(s)" >&2
  exit 1
}
echo "agents installed."
