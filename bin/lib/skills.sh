# shellcheck shell=bash
LLMCTX_SKILL_MARKER_NAME=".llmctx-managed.json"
# FROZEN at the pre-rename value, deliberately. llmctx_skill_is_managed_copy()
# compares this string for exact equality against .llmctx-managed.json in every
# installed skill. Changing it to jamesernet/agent-harness would make every
# skill already installed in a consumer repo read as unmanaged, and the
# installer would refuse to touch it. This is a protocol identifier like
# llmctx-hook and the llmctx:begin markers, not a label — see ADR-001,
# https://github.com/jamesernet/agent-harness/issues/21.
LLMCTX_SKILL_MANAGED_BY="jamesernet/llm-context"

# Resolve one runner/account selection. CLI override wins, then provider-qualified
# account config, then the legacy unqualified account key (Claude only), then
# the global key, then the deliberately small default.
# Resolve into globals so callers can retain the value AND its responsible source.
# The fifth argument records whether CLI input was present, including empty input.
# shellcheck disable=SC2034  # LLMCTX_BUNDLE_SOURCE is read by resolver callers.
llmctx_bundle_resolve() {
  local provider="$1" acct="$2" override="${3:-}" bundle_file="${4:-}"
  local override_set="${5:-}" key value status value_file
  local keys=()
  LLMCTX_BUNDLE_SELECTION=""
  LLMCTX_BUNDLE_SOURCE="--bundle"
  if [[ "$override_set" == 1 || -n "$override" ]]; then
    [[ -n "$override" ]] || {
      echo "error: empty bundle in --bundle" >&2
      return 1
    }
    LLMCTX_BUNDLE_SELECTION="$override"
    return 0
  fi
  if [[ -n "$acct" ]]; then
    keys+=("llmctx.skillBundle.$provider.$acct.value")
    # Git's final variable component requires a letter first, then letters,
    # digits or hyphens. Qualified account names are subsection components.
    if [[ "$provider" == claude && "$acct" =~ ^[a-zA-Z][a-zA-Z0-9-]*$ ]]; then
      keys+=("llmctx.skillBundle.$acct")
    fi
  fi
  keys+=(llmctx.skillBundle)
  value_file="$(mktemp "${TMPDIR:-/tmp}/llmctx-bundle-value.XXXXXX")" || return 1
  for key in "${keys[@]}"; do
    LLMCTX_BUNDLE_SOURCE="$key"
    if git config --global --includes --null --get "$key" >"$value_file" 2>/dev/null; then
      # Read the exact value, including trailing newlines. Verify its single
      # NUL terminator too, so embedded NULs cannot silently truncate a value.
      if ! IFS= read -r -d '' value <"$value_file" ||
        ! printf '%s\0' "$value" | cmp -s - "$value_file"; then
        rm -f "$value_file"
        echo "error: invalid bundle value in $key" >&2
        return 1
      fi
      rm -f "$value_file"
      [[ -n "$value" ]] || {
        echo "error: empty bundle in $key" >&2
        return 1
      }
      LLMCTX_BUNDLE_SELECTION="$value"
      return 0
    else
      status=$?
      [[ "$status" -eq 1 ]] || {
        rm -f "$value_file"
        echo "error: cannot read $key (git config exit $status)" >&2
        return 1
      }
    fi
  done
  rm -f "$value_file"
  LLMCTX_BUNDLE_SOURCE="implicit fallback"
  LLMCTX_BUNDLE_SELECTION=default
  [[ -z "$bundle_file" || -f "$bundle_file" ]] || LLMCTX_BUNDLE_SELECTION=all
}

llmctx_bundle_selection() {
  llmctx_bundle_resolve "$@" || return 1
  printf '%s\n' "$LLMCTX_BUNDLE_SELECTION"
}

llmctx_skill_hash_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

llmctx_skill_hash_stream() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | awk '{print $1}'
  else
    sha256sum | awk '{print $1}'
  fi
}

llmctx_skill_hash() {
  local source_dir="$1"
  (
    cd "$source_dir" || exit 1
    find . -type f ! -name "$LLMCTX_SKILL_MARKER_NAME" -print | LC_ALL=C sort |
      while IFS= read -r file; do
        printf '%s\n' "$file"
        llmctx_skill_hash_file "$file"
      done
  ) | llmctx_skill_hash_stream
}

# Adoption replaces an owner's whole directory. Compare entry names/types,
# file bytes and POSIX modes separately from the managed content-hash format.
llmctx_skill_adoption_mode() {
  local mode
  mode="$(stat -f '%Lp' "$1" 2>/dev/null)" ||
    mode="$(stat -c '%a' "$1" 2>/dev/null)" || return 1
  printf '%s\n' "$mode"
}

llmctx_skill_adoption_matches() (
  local source_dir="$1" destination="$2" i source_entry destination_entry
  local source_mode destination_mode
  local source_entries=() destination_entries=()
  # Inventory and literal name equality must not inherit caller filtering,
  # case matching or glob failure behavior. Refuse if normalization fails.
  unset -v GLOBIGNORE || return 1
  shopt -u nocasematch failglob nocaseglob || return 1
  set +f || return 1
  shopt -s dotglob nullglob || return 1
  [[ -d "$source_dir" && ! -L "$source_dir" && -r "$source_dir" && -x "$source_dir" &&
    -d "$destination" && ! -L "$destination" && -r "$destination" && -x "$destination" ]] || return 1
  # Check the actual pathname too: on a case-insensitive filesystem another
  # spelling can alias the marker that copy mode would write.
  [[ ! -e "$source_dir/$LLMCTX_SKILL_MARKER_NAME" && ! -L "$source_dir/$LLMCTX_SKILL_MARKER_NAME" &&
    ! -e "$destination/$LLMCTX_SKILL_MARKER_NAME" && ! -L "$destination/$LLMCTX_SKILL_MARKER_NAME" ]] || return 1
  source_mode="$(llmctx_skill_adoption_mode "$source_dir")" || return 1
  destination_mode="$(llmctx_skill_adoption_mode "$destination")" || return 1
  [[ "$source_mode" == "$destination_mode" ]] || return 1
  source_entries=("$source_dir"/*)
  destination_entries=("$destination"/*)
  [[ "${#source_entries[@]}" -eq "${#destination_entries[@]}" ]] || return 1
  for i in "${!source_entries[@]}"; do
    source_entry="${source_entries[$i]}"
    destination_entry="${destination_entries[$i]}"
    [[ "${source_entry##*/}" == "${destination_entry##*/}" &&
      "${source_entry##*/}" != "$LLMCTX_SKILL_MARKER_NAME" &&
      ! -L "$source_entry" && ! -L "$destination_entry" ]] || return 1
    if [[ -d "$source_entry" ]]; then
      llmctx_skill_adoption_matches "$source_entry" "$destination_entry" || return 1
    elif [[ -f "$source_entry" && -f "$destination_entry" ]]; then
      source_mode="$(llmctx_skill_adoption_mode "$source_entry")" || return 1
      destination_mode="$(llmctx_skill_adoption_mode "$destination_entry")" || return 1
      [[ "$source_mode" == "$destination_mode" ]] || return 1
      cmp -s "$source_entry" "$destination_entry" || return 1
    else
      return 1
    fi
  done
)

llmctx_skill_is_managed_copy() {
  local destination="$1"
  [[ -f "$destination/$LLMCTX_SKILL_MARKER_NAME" ]] &&
    jq -e --arg managed_by "$LLMCTX_SKILL_MANAGED_BY" '.managedBy == $managed_by' \
      "$destination/$LLMCTX_SKILL_MARKER_NAME" >/dev/null 2>&1
}

# Bundle resolution lives here because the installer and doctor must agree on
# what a bundle means. Two copies of this logic would drift, and doctor would
# then report a correctly narrowed install as broken.
llmctx_bundle_expand() {
  local bundles_file="$1" bundle="$2" seen="$3" out="$4" name skill
  grep -qxF "$bundle" "$seen" 2>/dev/null && return 0
  printf '%s\n' "$bundle" >>"$seen"
  while IFS='|' read -r name skill; do
    [[ "$name" == "$bundle" ]] || continue
    case "$skill" in
      '+'*) llmctx_bundle_expand "$bundles_file" "${skill#+}" "$seen" "$out" ;;
      '') ;;
      *) printf '%s\n' "$skill" >>"$out" ;;
    esac
  done <"$bundles_file"
}

llmctx_bundle_is_known() {
  local bundles_file="$1" spec="$2" b list
  [[ "$spec" == all ]] && return 0
  case "$spec" in '' | ,* | *, | *,,* | *$'\n'*) return 1 ;; esac
  [[ -f "$bundles_file" ]] || return 1
  IFS=',' read -r -a list <<<"$spec"
  for b in "${list[@]}"; do
    awk -F'|' 'NF > 1 && $0 !~ /^#/ {print $1}' "$bundles_file" | grep -xF -- "$b" >/dev/null || return 1
  done
  return 0
}

# The reserved bundle whose members `all` subtracts. A skill that bills a
# third-party API per run must not arrive because nobody chose a bundle: opt-in
# is enforced here rather than asserted in the skill's own prose. Naming the
# bundle still installs them, and a spec that names anything is never filtered.
LLMCTX_METERED_BUNDLE=metered

# Removes every member of the metered bundle from the name file <names>, in
# place. A bundles.conf with no metered block leaves the file untouched.
llmctx_bundle_drop_metered() {
  local bundles_file="$1" names="$2" metered seen kept
  [[ -f "$bundles_file" ]] || return 0
  metered="$(mktemp "${TMPDIR:-/tmp}/llmctx-metered.XXXXXX")"
  seen="$(mktemp "${TMPDIR:-/tmp}/llmctx-metered-seen.XXXXXX")"
  kept="$(mktemp "${TMPDIR:-/tmp}/llmctx-metered-kept.XXXXXX")"
  llmctx_bundle_expand "$bundles_file" "$LLMCTX_METERED_BUNDLE" "$seen" "$metered"
  LC_ALL=C sort -u "$metered" -o "$metered"
  if [[ -s "$metered" ]]; then
    LC_ALL=C sort -u "$names" -o "$names"
    comm -23 "$names" "$metered" >"$kept"
    cat "$kept" >"$names"
  fi
  rm -f "$metered" "$seen" "$kept"
}

# Which skills a bundle spec installs, one name per line, into <out>.
llmctx_bundle_skills() {
  local src="$1" spec="$2" out="$3"
  local bundles_file="$src/skills/bundles.conf"
  local available seen raw dir b list
  available="$(mktemp "${TMPDIR:-/tmp}/llmctx-bundle-avail.XXXXXX")"
  seen="$(mktemp "${TMPDIR:-/tmp}/llmctx-bundle-seen.XXXXXX")"
  raw="$(mktemp "${TMPDIR:-/tmp}/llmctx-bundle-raw.XXXXXX")"
  for dir in "$src"/skills/*/ "$src"/vendor/*/; do
    [[ -f "$dir/SKILL.md" ]] || continue
    basename "$dir" >>"$available"
  done
  LC_ALL=C sort -u "$available" -o "$available"
  if [[ "$spec" == all ]]; then
    cp "$available" "$out"
    llmctx_bundle_drop_metered "$bundles_file" "$out"
  else
    IFS=',' read -r -a list <<<"$spec"
    for b in "${list[@]}"; do
      llmctx_bundle_expand "$bundles_file" "$b" "$seen" "$raw"
    done
    LC_ALL=C sort -u "$raw" -o "$raw"
    comm -12 "$raw" "$available" >"$out"
  fi
  rm -f "$available" "$seen" "$raw"
}
