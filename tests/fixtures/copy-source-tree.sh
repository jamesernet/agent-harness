# shellcheck shell=bash
# Snapshot source files from the working tree, including uncommitted changes.
# Ignored generated output and Git metadata do not belong in source fixtures.
# Use full copies for fixture-to-fixture data; this helper is for source only.
# copy_source_tree <source> <destination> [source-relative pathspec ...]
copy_source_tree() (
  set -euo pipefail
  local src="$1" dest="$2" variable
  shift 2
  # Hooks export Git-local variables; this snapshot belongs to src, not them.
  while IFS= read -r variable; do
    unset "$variable"
  done < <(git rev-parse --local-env-vars)
  mkdir -p "$dest"
  (
    cd "$src" || exit
    git ls-files -z --cached --others --exclude-standard -- "$@" |
      while IFS= read -r -d '' path; do
        # Skip deleted files and directories, including nested repositories.
        if [[ -f "$path" || -L "$path" ]]; then printf '%s\0' "$path"; fi
      done |
      tar -cf - --null -T -
    # bsdtar stops reading at the end-of-archive marker and exits 0, leaving the
    # writer's record padding unread. Draining the rest keeps the writer's last
    # write from meeting a closed pipe, which pipefail reports as a failure (#463).
  ) | { tar -xf - -C "$dest" && cat >/dev/null; }
)
