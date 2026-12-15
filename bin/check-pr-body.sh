#!/usr/bin/env bash
# Checks a pull request body on stdin against two operating rules.
#   R5: the body names an issue in OWNER/REPO, or carries a line
#       `No issue: <reason>`.
#   R3: given the file of changed paths, one per line, a change under bin/ or
#       a skill's scripts/ comes with a change under tests/, or the body carries
#       a line `No test: <reason>`.
# CI's pr-body job runs it; it runs locally the same way:
#   gh pr view N --json body --jq .body |
#     bin/check-pr-body.sh OWNER/REPO <(git diff --name-only --no-renames origin/main...)
set -euo pipefail

[[ ("$#" -eq 1 || "$#" -eq 2) && "$1" == */* ]] || {
  echo "usage: bin/check-pr-body.sh OWNER/REPO [CHANGED_PATHS_FILE] < body" >&2
  exit 2
}
repo="$1"
changed=""
if [[ "$#" -eq 2 ]]; then
  changed="$(cat -- "$2")" || {
    echo "cannot read the changed-paths file: $2" >&2
    exit 2
  }
fi
body="$(cat)"
failed=0

# A way out is a line of its own that starts with its label and has a reason.
way_out() { grep -Eiq -- "^[[:space:]]*$1:[[:space:]]*[^[:space:]]" <<<"$body"; }

# R5. ERE-escape the repository name; owner and repository names allow only
# letters, digits, '-', '_' and '.', so '.' is the one metacharacter.
repo_re="${repo//./\\.}"
# A reference ends at a non-word character, so #12abc and repoX do not count.
end='([^[:alnum:]_]|$)'
issue="(#|$repo_re#)[0-9]+$end"
keyword='(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)'
links=(
  # GitHub's closing keywords, any case, optionally followed by a colon.
  "(^|[^[:alnum:]_])$keyword([[:space:]]*:[[:space:]]*|[[:space:]]+)$issue"
  "(^|[^[:alnum:]_])part[[:space:]]+of[[:space:]]+$issue"
  "https://github\\.com/$repo_re/issues/[0-9]+$end"
)
names_issue=0
for link in "${links[@]}"; do
  if grep -Eiq -- "$link" <<<"$body"; then
    names_issue=1
    break
  fi
done
if [[ "$names_issue" -eq 1 ]] || way_out 'no issue'; then
  echo "pull request body names its issue"
else
  failed=1
  cat >&2 <<EOF
The pull request body names no issue in $repo (R5).
Add one of these to the body, then save it; the check runs again:
  Closes #N    (or Fixes / Resolves, or any GitHub closing keyword)
  Part of #N   (for work that does not finish the issue)
  https://github.com/$repo/issues/N
  No issue: <reason>   (on a line of its own, for work with no issue)
EOF
fi

# R3. Only the paths decide; documentation is exempt because it is neither.
# Git quotes a path with unusual characters ("bin/caf\303\251.sh"), so a
# leading quote is allowed.
if [[ "$#" -eq 2 ]]; then
  code="$(grep -E '^"?(bin/|skills/.*/scripts/)' <<<"$changed" || true)"
  if [[ -z "$code" ]]; then
    echo "no change under bin/ or a skill's scripts/"
  elif grep -Eq '^"?tests/' <<<"$changed"; then
    echo "the code change comes with a test change"
  elif way_out 'no test'; then
    echo "the body says why the code change has no test change"
  else
    failed=1
    {
      echo "The pull request changes code and nothing under tests/ (R3):"
      sed -n '1,10s/^/  /p' <<<"$code"
      cat <<'EOF'
Add or change a test that covers the change, or add this line to the body,
then save it; the check runs again:
  No test: <reason>   (on a line of its own, for a change no test can show)
EOF
    } >&2
  fi
fi

exit "$failed"
