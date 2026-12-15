#!/usr/bin/env bash
# R5: every pull request traces to an issue. Reads a pull request body on
# stdin and passes when it names an issue in OWNER/REPO, or carries a line
# `No issue: <reason>`. CI's pr-body job runs it; it runs locally the same way:
#   gh pr view N --json body --jq .body | bin/check-pr-body.sh OWNER/REPO
set -euo pipefail

[[ "$#" -eq 1 && "$1" == */* ]] || {
  echo "usage: bin/check-pr-body.sh OWNER/REPO < body" >&2
  exit 2
}
repo="$1"
body="$(cat)"

# ERE-escape the repository name; owner and repository names allow only
# letters, digits, '-', '_' and '.', so '.' is the one metacharacter.
repo_re="${repo//./\\.}"
# A reference ends at a non-word character, so #12abc and repoX do not count.
end='([^[:alnum:]_]|$)'
issue="(#|$repo_re#)[0-9]+$end"
keyword='(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)'

forms=(
  # GitHub's closing keywords, any case, optionally followed by a colon.
  "(^|[^[:alnum:]_])$keyword([[:space:]]*:[[:space:]]*|[[:space:]]+)$issue"
  "(^|[^[:alnum:]_])part[[:space:]]+of[[:space:]]+$issue"
  "https://github\\.com/$repo_re/issues/[0-9]+$end"
  # The way out: a line of its own, with a reason.
  "^[[:space:]]*no issue:[[:space:]]*[^[:space:]]"
)
for form in "${forms[@]}"; do
  if grep -Eiq -- "$form" <<<"$body"; then
    echo "pull request body names its issue"
    exit 0
  fi
done

cat >&2 <<EOF
The pull request body names no issue in $repo (R5).
Add one of these to the body, then save it; the check runs again:
  Closes #N    (or Fixes / Resolves, or any GitHub closing keyword)
  Part of #N   (for work that does not finish the issue)
  https://github.com/$repo/issues/N
  No issue: <reason>   (on a line of its own, for work with no issue)
EOF
exit 1
