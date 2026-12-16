#!/usr/bin/env bash
set -euo pipefail

# The reference org-profile publish script (#230): templates/org-profile/
# publish_org_profile.py, which an org copies into its materials repo. Its own
# unittest suite builds scratch materials and .github repos, so nothing here
# touches the network or a real repo. The suite ships with the script; this
# wrapper only runs it as part of tests/run.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
DIR="$SRC/templates/org-profile"

command -v python3 >/dev/null || {
  echo "org-profile publish tests: skipped (no python3)"
  exit 0
}
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' || {
  echo "org-profile publish tests: skipped (python3 is older than 3.11, which tomllib needs)"
  exit 0
}

if ! out="$(cd "$DIR" && python3 -m unittest -b test_publish_org_profile 2>&1)"; then
  printf '%s\n' "$out" >&2
  echo "org-profile publish test failed" >&2
  exit 1
fi
# Name the skips too ("OK (skipped=1)"), so a test that stops running is seen.
echo "org-profile publish tests: passed ($(printf '%s\n' "$out" | grep -E '^(Ran |OK)' | paste -sd ';' - || true))"
