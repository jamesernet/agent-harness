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

# Prints "<hash>" per file, one line each, from one hasher call per chunk.
# Fails when a hasher fails or does not print one line per file. Its errors are
# dropped: the per-file fallback reports them.
llmctx_skill_hash_batch() {
  local out count
  if command -v shasum >/dev/null 2>&1; then
    out="$(shasum -a 256 -- "$@" 2>/dev/null)" || return 1
  else
    out="$(sha256sum -- "$@" 2>/dev/null)" || return 1
  fi
  count="$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
  [[ "$count" -eq "$#" ]] || return 1
  printf '%s\n' "$out" | awk '{print $1}'
}

llmctx_skill_hash() {
  local source_dir="$1"
  (
    cd "$source_dir" || exit 1
    # One hasher process per chunk of files instead of one per file. The batch
    # runs only when find succeeded and every line is a name it printed whole:
    # it starts with "./" and holds no backslash, which hashers escape. A name
    # holding a newline prints pieces, and a piece that does not start with
    # "./" can read as a hasher option or as stdin. Those cases, and any hasher
    # failure, run the per-file pipeline below unchanged, so the hash and exit
    # status are the same as before.
    local list files=() file hash hashes="" chunk batch_ok=1 i=0 n
    if list="$(find . -type f ! -name "$LLMCTX_SKILL_MARKER_NAME" -print 2>/dev/null && printf x)"; then
      while IFS= read -r file; do files+=("$file"); done < <(printf '%s' "${list%x}" | LC_ALL=C sort)
    else
      batch_ok=0
    fi
    n="${#files[@]}"
    if [[ "$batch_ok" -eq 1 && "$n" -gt 0 ]]; then
      for file in "${files[@]}"; do
        [[ "$file" == ./* && "$file" != *\\* ]] || {
          batch_ok=0
          break
        }
      done
    fi
    while [[ "$batch_ok" -eq 1 && "$i" -lt "$n" ]]; do
      chunk="$(llmctx_skill_hash_batch "${files[@]:$i:200}")" || {
        batch_ok=0
        break
      }
      hashes="$hashes$chunk"$'\n'
      i=$((i + 200))
    done
    if [[ "$batch_ok" -eq 1 ]]; then
      i=0
      while [[ "$i" -lt "$n" ]] && IFS= read -r hash; do
        printf '%s\n%s\n' "${files[$i]}" "$hash"
        i=$((i + 1))
      done <<<"${hashes%$'\n'}"
    else
      find . -type f ! -name "$LLMCTX_SKILL_MARKER_NAME" -print | LC_ALL=C sort |
        while IFS= read -r file; do
          printf '%s\n' "$file"
          llmctx_skill_hash_file "$file"
        done
    fi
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

# Resolve existing symlinks component by component without creating missing
# directories. Unlike realpath, this works on stock macOS and for a target whose
# parent or symlink destination has not been installed yet.
llmctx_skill_physical_target() {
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
# Probe only in an existing ancestor outside every selected destination, given
# after the two suffixes; never create an account home to find out whether its
# spelling aliases another one. Returns 0 for an alias, 1 for none, 2 when the
# comparison cannot be made safely.
llmctx_skill_suffixes_alias() (
  local ancestor="$1" left="$2" right="$3" current selected probe
  shift 3
  [[ -n "$left" && -n "$right" ]] || return 1
  current="$ancestor"
  while :; do
    for selected in "$@"; do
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
# different skill sets. The installer refuses through this before it creates or
# prunes any target, and a caller can run it first to learn whether an install
# would be refused.
#
# Arguments come in threes, one per account: a label (provider/account), the
# account's configured skills target, and a file of its resolved skill names.
# Prints to stderr one error line for every pair that resolves to one physical
# directory with different selections, and for every pair it cannot compare a
# line giving the reason, then one naming the pair; a target it cannot resolve
# gets one line. Returns 1 if it printed any, 2 on a malformed argument list,
# otherwise 0. It creates no target and changes none. An absent spelling is compared with a
# temporary probe directory in an existing ancestor, removed before returning.
llmctx_skill_target_conflicts() {
  local labels=() targets=() selections=() physical=() ancestors=() suffixes=()
  local i j ancestor suffix probe_status found=0
  while [[ "$#" -gt 0 ]]; do
    [[ "$#" -ge 3 ]] || {
      echo "error: llmctx_skill_target_conflicts takes a label, a target and a selection file per account" >&2
      return 2
    }
    labels+=("$1")
    targets+=("$2")
    selections+=("$3")
    shift 3
  done
  for i in "${!targets[@]}"; do
    physical+=("$(llmctx_skill_physical_target "${targets[$i]}")") || return 1
  done
  for i in "${!targets[@]}"; do
    # The target may not exist yet. Compare its existing ancestor by filesystem
    # identity so case aliases on macOS are recognized before skills/ is created.
    ancestor="${physical[$i]}"
    suffix=""
    while [[ ! -d "$ancestor" && "$ancestor" != / ]]; do
      suffix="/${ancestor##*/}$suffix"
      ancestor="$(dirname "$ancestor")"
    done
    ancestors+=("$ancestor")
    suffixes+=("$suffix")
    for ((j = 0; j < i; j++)); do
      cmp -s "${selections[$i]}" "${selections[$j]}" && continue
      if [ "${physical[$i]}" != "${physical[$j]}" ]; then
        [[ "${ancestors[$i]}" -ef "${ancestors[$j]}" ]] || continue
        if [ "${suffixes[$i]}" != "${suffixes[$j]}" ]; then
          probe_status=0
          llmctx_skill_suffixes_alias "${ancestors[$i]}" "${suffixes[$i]}" \
            "${suffixes[$j]}" "${physical[@]}" || probe_status=$?
          [[ "$probe_status" != 1 ]] || continue
          if [[ "$probe_status" != 0 ]]; then
            echo "error: cannot compare skills targets for ${labels[$j]} (${targets[$j]}) and ${labels[$i]} (${targets[$i]})" >&2
            found=1
            continue
          fi
        fi
      fi
      echo "error: conflicting skill selections for ${labels[$j]} (${targets[$j]}) and ${labels[$i]} (${targets[$i]}) share one skills target" >&2
      found=1
    done
  done
  return "$found"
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
