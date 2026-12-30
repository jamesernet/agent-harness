# shellcheck shell=bash

# Shared publication definitions. Importing this library does not sync files.
# The executable owns argument parsing and calls these helpers explicitly.

# Live destinations are consumer-owned data, read only when publication runs.
# source | consumer repo root | target path relative to consumer root
# shellcheck disable=SC2034 # read by the executable
SYNC_MAP=()

publish_relative_path() {
  case "/$1/" in
    '//'*) return 1 ;;
    *'/../'* | *'/./'* | *'//'*) return 1 ;;
    *'|'*) return 1 ;;
  esac
}

# Symlinks and existing non-directory parents below either root are rejected.
# Root aliases are allowed; their physical path is the selected root.
publish_contained_path() {
  local current="$1" rest="$2" part
  while [[ -n "$rest" ]]; do
    part="${rest%%/*}"
    current="$current/$part"
    case "$part" in .[gG][iI][tT]) return 1 ;; esac
    [[ ! -L "$current" ]] || return 1
    if [[ "$rest" == */* && -e "$current" && ! -d "$current" ]]; then
      return 1
    fi
    [[ "$rest" == */* ]] || break
    rest="${rest#*/}"
  done
}

load_publish_map() {
  local config status=0 entry source_rel repo_root target_rel record=0
  SYNC_MAP=()
  config="$(mktemp "${TMPDIR:-/tmp}/publish-map.XXXXXX")" || return 2
  # NUL separators preserve embedded newlines, which are invalid map data.
  git config --global --includes --null --get-all llmctx.publish >"$config" || status=$?
  if [[ "$status" != 0 ]]; then
    rm -f "$config"
    if [[ "$status" == 1 ]]; then return 0; fi
    echo "cannot read global llmctx.publish configuration" >&2
    return 2
  fi
  while IFS= read -r -d '' entry; do
    record=$((record + 1))
    IFS='|' read -r source_rel repo_root target_rel <<<"$entry"
    # shellcheck disable=SC2088 # a literal ~/ is expanded by this loader
    case "$repo_root" in '~/'*) repo_root="$HOME/${repo_root#\~/}" ;; esac
    if [[ "$entry" == *$'\n'* || "$entry" == *$'\r'* || "$repo_root" != /* ]] ||
      ! publish_relative_path "$source_rel" || ! publish_relative_path "$target_rel"; then
      echo "invalid llmctx.publish entry $record: expected relative-source|absolute-root|relative-target" >&2
      status=2
      break
    fi
    SYNC_MAP+=("$source_rel|$repo_root|$target_rel")
  done <"$config"
  rm -f "$config"
  return "$status"
}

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
  local source_rel="$1" src="$2" dest="$3" dest_dir tmp marker quoted_tmp
  dest_dir="$(dirname "$dest")"
  mkdir -p "$dest_dir"
  marker="$(marker_line "$source_rel")"
  tmp="$(mktemp "$dest_dir/.llmctx-publish.XXXXXX")"
  # Expand $tmp now, not at trap time, quoted for the shell: the path carries
  # the destination's directory, which can hold an apostrophe (#723).
  printf -v quoted_tmp '%q' "$tmp"
  # shellcheck disable=SC2064
  trap "rm -f -- $quoted_tmp" RETURN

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
