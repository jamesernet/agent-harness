#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=bin/lib/skills.sh
source "$SCRIPT_DIR/lib/skills.sh"
# shellcheck source=bin/lib/accounts.sh
source "$SCRIPT_DIR/lib/accounts.sh"

mode=copy
bundle_opt=""
bundle_opt_set=0
account=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --dev)
      mode=dev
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
    --bundle)
      bundle_opt_set=1
      bundle_opt="${2:-}"
      shift 2
      ;;
    --bundle=*)
      bundle_opt_set=1
      bundle_opt="${1#--bundle=}"
      shift
      ;;
    *)
      echo "usage: agent-harness skills install [--dev] [--bundle <name>] [--account <name>]" >&2
      exit 2
      ;;
  esac
done

# The chosen bundle is machine state, not repository state, so it lives in
# global git config alongside the other llmctx.* keys rather than in a file this
# repository would then have to gitignore. Without it, `agent-harness install` would
# return to the configured selection or `default` on the next run — which is the
# failure that makes people stop trusting a narrowing tool.
#
# Resolution is per account, because one machine runs accounts with genuinely
# different needs — a fintech backend and a marketing site share almost nothing.
# A single global key would let a plain `agent-harness install` re-apply one account's
# choice to every other account, which is the same silent widening one level up.
command -v jq >/dev/null 2>&1 || {
  echo "error: jq is required to install managed skills" >&2
  exit 1
}
if ! command -v shasum >/dev/null 2>&1 && ! command -v sha256sum >/dev/null 2>&1; then
  echo "error: shasum or sha256sum is required to install managed skills" >&2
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

is_managed_link() {
  local destination="$1" link_target
  [[ -L "$destination" ]] || return 1
  link_target="$(readlink "$destination")"
  case "$link_target" in
    "$SRC"/skills/* | "$SRC"/vendor/*) return 0 ;;
    *) return 1 ;;
  esac
}

replace_managed_destination() {
  local staged="$1" destination="$2" backup_root
  backup_root="$(mktemp -d "$(dirname "$destination")/.llmctx-backup.XXXXXX")" || return 1
  if ! mv "$destination" "$backup_root/skill"; then
    rmdir "$backup_root"
    return 1
  fi
  if mv "$staged" "$destination"; then
    rm -rf "$backup_root"
  else
    mv "$backup_root/skill" "$destination" || return 1
    rmdir "$backup_root" || return 1
    return 1
  fi
}

# An unmanaged directory whose entries, file bytes and POSIX modes match the
# source can be ADOPTED. The Cloudflare
# plugin writes its skills into the same directory this installer manages, at
# upstream HEAD, and when our pin is that same commit the two copies differ only
# by the marker -- reporting that as a conflict stopped bootstrap short of the
# branch backstop (#104) over bytes that would not have changed. Content that
# differs is still a conflict, in either direction: an upstream move past our
# pin surfaces here, which is the signal to re-pin (#36).
install_copy() {
  local source_dir="$1" destination="$2" source_path="$3" content_hash staged adopted=0
  content_hash="$(llmctx_skill_hash "$source_dir")" || return 1
  if [[ -L "$destination" ]]; then
    if ! is_managed_link "$destination"; then
      echo "conflict: $destination is an unmanaged symlink" >&2
      return 1
    fi
  elif [[ -e "$destination" ]] && ! llmctx_skill_is_managed_copy "$destination"; then
    if llmctx_skill_adoption_matches "$source_dir" "$destination"; then
      adopted=1
    else
      echo "conflict: $destination is not managed by agent-harness" >&2
      return 1
    fi
  fi

  staged="$(mktemp -d "$(dirname "$destination")/.llmctx-skill.XXXXXX")" || return 1
  cp -R "$source_dir/." "$staged/" || {
    rm -rf "$staged"
    return 1
  }
  if ! jq -n \
    --arg managed_by "$LLMCTX_SKILL_MANAGED_BY" \
    --arg source_path "$source_path" \
    --arg source_revision "$source_revision" \
    --arg source_version "$source_version" \
    --arg content_hash "$content_hash" \
    '{schemaVersion:1,managedBy:$managed_by,mode:"copy",sourcePath:$source_path,sourceRevision:$source_revision,sourceVersion:$source_version,contentHash:$content_hash}' \
    >"$staged/$LLMCTX_SKILL_MARKER_NAME"; then
    rm -rf "$staged"
    return 1
  fi

  if [[ -e "$destination" || -L "$destination" ]]; then
    replace_managed_destination "$staged" "$destination" || return 1
    if ((adopted)); then
      echo "adopted: $destination (identical content; marker written)"
    else
      echo "updated: $destination ($source_version)"
    fi
  else
    mv "$staged" "$destination" || return 1
    echo "installed: $destination ($source_version)"
  fi
}

install_dev_link() {
  local source_dir="$1" destination="$2"
  if [[ -L "$destination" ]]; then
    if is_managed_link "$destination"; then
      ln -sfn "$source_dir" "$destination" || return 1
      echo "linked: $destination"
      return
    fi
    echo "conflict: $destination is an unmanaged symlink" >&2
    return 1
  elif [[ -e "$destination" ]]; then
    if llmctx_skill_is_managed_copy "$destination" ||
      llmctx_skill_adoption_matches "$source_dir" "$destination"; then
      rm -rf "$destination" || return 1
    else
      echo "conflict: $destination is not managed by agent-harness" >&2
      return 1
    fi
  fi
  ln -s "$source_dir" "$destination" || return 1
  echo "linked: $destination"
}

skill_names="$(mktemp "${TMPDIR:-/tmp}/llmctx-skill-names.XXXXXX")"
available="$(mktemp "${TMPDIR:-/tmp}/llmctx-skill-avail.XXXXXX")"
seen_bundles="$(mktemp "${TMPDIR:-/tmp}/llmctx-skill-seen.XXXXXX")"
selection_dir="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-skill-selection.XXXXXX")"
trap 'rm -f "$skill_names" "$available" "$seen_bundles"; rm -rf "$selection_dir"' EXIT
for source_dir in "$SRC"/skills/*/ "$SRC"/vendor/*/; do
  [[ -f "$source_dir/SKILL.md" ]] || continue
  basename "$source_dir" >>"$available"
done

bundles_file="$SRC/skills/bundles.conf"

# An unknown bundle must fail loudly and change nothing, so every target's
# bundle is validated before the first install prunes anything.
validate_bundle() {
  local spec="$1" b
  [[ "$spec" == all ]] && return 0
  [[ -f "$bundles_file" ]] || {
    echo "error: no $bundles_file" >&2
    exit 1
  }
  # Validate each name in a comma-separated list BEFORE resolving any of them.
  # Resolving an unknown name to the empty set would prune every installed
  # skill over one missing letter. Validating the joined string instead of its
  # parts is what made `webapp,fintech` report itself as an unknown bundle.
  llmctx_bundle_is_known "$bundles_file" "$spec" || {
    echo "error: unknown bundle in '$spec'" >&2
    echo "available: $(grep -v '^#' "$bundles_file" | grep -v '^$' | cut -d'|' -f1 | sort -u | tr '\n' ' ')all" >&2
    exit 2
  }
}

# Resolve one bundle spec into $skill_names.
resolve_skills() {
  local spec="$1" b want
  : >"$skill_names"
  : >"$seen_bundles"
  if [[ "$spec" == all ]]; then
    cp "$available" "$skill_names"
    LC_ALL=C sort -o "$skill_names" "$skill_names"
    # `all` is everything this repository ships EXCEPT what bills money. The
    # subtraction is code rather than a line in bundles.conf because `all` does
    # not read that file, which is how "opt-in, never bundled by default" came
    # to be true of a bundle nobody had selected and false of the default.
    llmctx_bundle_drop_metered "$bundles_file" "$skill_names"
    return
  fi
  # A bundle naming a skill this release does not ship is a stale bundles.conf,
  # not a reason to fail the install — report it and carry on.
  : >"$seen_bundles"
  IFS=',' read -r -a bundle_list <<<"$spec"
  for b in "${bundle_list[@]}"; do
    llmctx_bundle_expand "$bundles_file" "$b" "$seen_bundles" "$skill_names"
  done
  while IFS= read -r want; do
    grep -qxF "$want" "$available" || echo "warning: bundle names unknown skill '$want'" >&2
  done < <(LC_ALL=C sort -u "$skill_names")
  llmctx_bundle_skills "$SRC" "$spec" "$skill_names"
}

# Duplicates are checked against the WHOLE catalogue, not the selected set: the
# namespace is flat across skills/ and vendor/, so a collision is a packaging
# fault regardless of which bundle is installed today. Checking only the
# selection would let one ship and surface later, for whoever first picks a
# bundle containing both.
duplicate_names="$(LC_ALL=C sort "$available" | uniq -d)"
[[ -z "$duplicate_names" ]] || {
  echo "error: duplicate skill names:" >&2
  echo "$duplicate_names" >&2
  exit 1
}

# One skills directory per registered provider account, because the alternative
# is a machine where `agent-harness skills install` reports success and one login has
# no skills at all — which is the state this replaced.
accounts="$(llmctx_accounts_selected "$account")" || exit 1
targets=()
target_accounts=()
target_providers=()
while IFS=$'\t' read -r account_name account_dir; do
  [[ -n "$account_name" ]] || continue
  targets+=("$account_dir/skills")
  target_accounts+=("$account_name")
  target_providers+=(claude)
done <<<"$accounts"
# A run narrowed to one Claude account remains Claude-only for compatibility.
# A normal run covers every registered Codex home. Provider-qualified account
# keys let Claude and Codex keep independent selections.
if [[ -z "$account" ]]; then
  codex_accounts="$(llmctx_accounts codex)" || exit 1
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    targets+=("$account_dir/skills")
    target_accounts+=("$account_name")
    target_providers+=(codex)
  done <<<"$codex_accounts"
fi

# Validate every target's bundle up front: a typo on the second account must
# not leave the first one already pruned.
target_bundles=()
for i in "${!targets[@]}"; do
  # Use the resolver's raw result: command substitution strips trailing newlines
  # from both CLI and configured input before validation could reject them.
  llmctx_bundle_resolve "${target_providers[$i]}" "${target_accounts[$i]}" \
    "$bundle_opt" "$bundles_file" "$bundle_opt_set" || exit 1
  target_bundle="$LLMCTX_BUNDLE_SELECTION"
  validate_bundle "$target_bundle"
  target_bundles+=("$target_bundle")
  resolve_skills "$target_bundle"
  cp "$skill_names" "$selection_dir/$i"
done

# Resolve existing symlinks component by component without creating missing
# directories. Unlike realpath, this works on stock macOS and for a target whose
# parent or symlink destination has not been installed yet.
physical_skill_target() {
  local remaining="${1#/}" physical="" part link links=0
  while [[ -n "$remaining" ]]; do
    part="${remaining%%/*}"
    if [[ "$remaining" == */* ]]; then
      remaining="${remaining#*/}"
    else
      remaining=""
    fi
    case "$part" in
      '' | .) continue ;;
      ..) physical="${physical%/*}" ;;
      *)
        physical="$physical/$part"
        if [[ -L "$physical" ]]; then
          links=$((links + 1))
          [[ "$links" -le 40 ]] || {
            echo "error: cannot resolve skills target '$1': too many symlinks" >&2
            return 1
          }
          link="$(readlink "$physical")" || return 1
          case "$link" in
            /*) physical="" ;;
            *) physical="${physical%/*}" ;;
          esac
          remaining="${link#/}${remaining:+/$remaining}"
        fi
        ;;
    esac
  done
  printf '%s\n' "${physical:-/}"
}

# Compare absent suffix spellings using the containing filesystem itself.
# Probe only in an existing ancestor outside every selected destination; never
# create an account home to find out whether its spelling aliases another one.
skill_suffixes_alias() (
  local ancestor="$1" left="$2" right="$3" current selected probe
  [[ -n "$left" && -n "$right" ]] || return 1
  current="$ancestor"
  while :; do
    for selected in "${physical_targets[@]}"; do
      if [[ "$current" -ef "$selected" ]]; then
        echo "error: cannot safely compare absent skills paths inside selected target '$selected'" >&2
        return 2
      fi
    done
    [[ "$current" != / ]] || break
    current="$(dirname "$current")"
  done
  probe="$(mktemp -d "$ancestor/.llmctx-target-probe.XXXXXX")" || {
    echo "error: cannot probe absent skills paths in '$ancestor'" >&2
    return 2
  }
  trap 'rm -rf "$probe"' EXIT
  mkdir -p "$probe$left" || return 2
  [[ "$probe$left" -ef "$probe$right" ]]
)

# Account selections may differ, but one shared directory cannot hold two
# different skill sets. Check the saved resolutions before creating or pruning
# any target, including targets earlier in install order.
physical_targets=()
target_ancestors=()
target_suffixes=()
for i in "${!targets[@]}"; do
  physical_targets+=("$(physical_skill_target "${targets[$i]}")") || exit 1
done
for i in "${!targets[@]}"; do
  # The target may not exist yet. Compare its existing ancestor by filesystem
  # identity so case aliases on macOS are recognized before skills/ is created.
  ancestor="${physical_targets[$i]}"
  suffix=""
  while [[ ! -d "$ancestor" && "$ancestor" != / ]]; do
    suffix="/${ancestor##*/}$suffix"
    ancestor="$(dirname "$ancestor")"
  done
  target_ancestors+=("$ancestor")
  target_suffixes+=("$suffix")
  for ((j = 0; j < i; j++)); do
    cmp -s "$selection_dir/$i" "$selection_dir/$j" && continue
    if [[ "${physical_targets[$i]}" != "${physical_targets[$j]}" ]]; then
      [[ "${target_ancestors[$i]}" -ef "${target_ancestors[$j]}" ]] || continue
      if [[ "${target_suffixes[$i]}" != "${target_suffixes[$j]}" ]]; then
        probe_status=0
        skill_suffixes_alias "${target_ancestors[$i]}" "${target_suffixes[$i]}" \
          "${target_suffixes[$j]}" || probe_status=$?
        [[ "$probe_status" != 1 ]] || continue
        if [[ "$probe_status" != 0 ]]; then
          echo "error: cannot compare skills targets for ${target_providers[$j]}/${target_accounts[$j]} (${targets[$j]}) and ${target_providers[$i]}/${target_accounts[$i]} (${targets[$i]})" >&2
          exit 1
        fi
      fi
    fi
    echo "error: conflicting skill selections for ${target_providers[$j]}/${target_accounts[$j]} (${targets[$j]}) and ${target_providers[$i]}/${target_accounts[$i]} (${targets[$i]}) share one skills target" >&2
    exit 1
  done
done

failures=0
for i in "${!targets[@]}"; do
  target="${targets[$i]}"
  target_bundle="${target_bundles[$i]}"
  cp "$selection_dir/$i" "$skill_names"
  if [[ "$target_bundle" != all ]]; then
    echo "bundle: $target_bundle ($(wc -l <"$skill_names" | tr -d ' ') of $(wc -l <"$available" | tr -d ' ') skills)${target_accounts[$i]:+ [${target_accounts[$i]}]}"
  fi
  # A selected home can be a symlink to an absent directory. Create its
  # resolved destination first; mkdir -p through the dangling alias would fail.
  mkdir -p "${physical_targets[$i]}"
  # Keep the configured spelling traversable too, including missing/.. parts.
  mkdir -p "$target"

  for installed in "$target"/*; do
    [[ -e "$installed" || -L "$installed" ]] || continue
    name="$(basename "$installed")"
    grep -Fxq "$name" "$skill_names" && continue
    if is_managed_link "$installed"; then
      rm "$installed"
      echo "pruned: $installed"
    elif llmctx_skill_is_managed_copy "$installed"; then
      rm -rf "$installed"
      echo "pruned: $installed"
    fi
  done

  for source_dir in "$SRC"/skills/*/ "$SRC"/vendor/*/; do
    [[ -f "$source_dir/SKILL.md" ]] || continue
    source_dir="${source_dir%/}"
    name="$(basename "$source_dir")"
    grep -Fxq "$name" "$skill_names" || continue
    source_path="${source_dir#"$SRC/"}"
    destination="$target/$name"
    if [[ "$mode" == dev ]]; then
      install_dev_link "$source_dir" "$destination" || failures=$((failures + 1))
    else
      install_copy "$source_dir" "$destination" "$source_path" || failures=$((failures + 1))
    fi
  done
done

[[ "$failures" -eq 0 ]] || {
  echo "skill installation completed with $failures conflict(s)" >&2
  exit 1
}
echo "skills installed in $mode mode."
