#!/usr/bin/env bash
# Checks a pull request body on stdin against four operating rules.
#   R5: the body names an issue in OWNER/REPO, or carries a line
#       `No issue: <reason>`.
#   R3: given the file of changed paths, one per line, a change under bin/ or
#       a skill's scripts/ comes with a change under tests/, or the body carries
#       a line `No test: <reason>`.
#   R6: given the changed paths, a change that trips a decision-record trigger
#       comes with a body that names an ADR-NNN, or a line `No ADR: <reason>`.
#       A new top-level directory is a trigger only when the file of the
#       base's top-level directories is given too.
#   R7: given the changed paths, a change to a probed skill's files comes with a
#       line `Probe: <skill> <passed>/<total>, <model>` for each probed skill it
#       changes, whose total is the number of cases a probe of that skill
#       sends (`evaluate.py counts`, #492), or a line `No probe: <reason>`.
#       A probed skill is one named in tests/skill-scenarios/cases.json; its
#       files are the ones the evaluator hands the agent (`evaluate.py files`).
#       The body is all that is read; no model runs here (#142).
# CI's pr-body job runs it; it runs locally the same way:
#   gh pr view N --json body --jq .body |
#     bin/check-pr-body.sh OWNER/REPO \
#       <(git diff --name-only --no-renames origin/main...) \
#       <(git ls-tree -d --name-only origin/main)
set -euo pipefail

[[ "$#" -ge 1 && "$#" -le 3 && "$1" == */* ]] || {
  echo "usage: bin/check-pr-body.sh OWNER/REPO [CHANGED_PATHS_FILE [BASE_DIRS_FILE]] < body" >&2
  exit 2
}
repo="$1"
changed=""
if [[ "$#" -ge 2 ]]; then
  changed="$(cat -- "$2")" || {
    echo "cannot read the changed-paths file: $2" >&2
    exit 2
  }
fi
base_dirs=""
if [[ "$#" -eq 3 ]]; then
  # git quotes a name with unusual characters; compare it unquoted.
  base_dirs="$(sed 's/^"//; s/"$//' <"$3")" || {
    echo "cannot read the base-directories file: $3" >&2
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
if [[ "$#" -ge 2 ]]; then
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

# R7. The skill files a change touches come from the evaluator, so this list
# and the files a probe is given cannot drift apart.
if [[ "$#" -ge 2 ]]; then
  probed="$(PYTHONDONTWRITEBYTECODE=1 python3 "$(dirname "${BASH_SOURCE[0]}")/../tests/skill-scenarios/evaluate.py" files)" || {
    echo "cannot list the probed skills' files with tests/skill-scenarios/evaluate.py" >&2
    exit 2
  }
  unquoted="$(sed 's/^"//; s/"$//' <<<"$changed")"
  needing=""
  touched=""
  while IFS=$'\t' read -r skill path; do
    [[ -n "$skill" ]] || continue
    if grep -Fxq -- "$path" <<<"$unquoted"; then
      grep -Fxq -- "$skill" <<<"$needing" || needing+="$skill"$'\n'
      touched+="  $skill: $path"$'\n'
    fi
  done <<<"$probed"
  # A deleted top-level Markdown file is no longer in the list above, and its
  # removal changes what the skill's agent is given.
  while IFS= read -r skill; do
    [[ -n "$skill" ]] || continue
    gone="$(grep -E -- "^skills/${skill}/[^/]+\.md\$" <<<"$unquoted" || true)"
    [[ -n "$gone" ]] || continue
    grep -Fxq -- "$skill" <<<"$needing" || needing+="$skill"$'\n'
    while IFS= read -r path; do
      grep -Fxq -- "  $skill: $path" <<<"$touched" || touched+="  $skill: $path"$'\n'
    done <<<"$gone"
  done < <(cut -f1 <<<"$probed" | sort -u)
  if [[ -z "$needing" ]]; then
    echo "no change to a probed skill's files"
  elif way_out 'no probe'; then
    echo "the body says why the change to a probed skill has no probe"
  else
    # The total a line must carry is the number of cases a probe of that skill
    # sends, counted by the evaluator the way its run counts them (#492).
    counts="$(PYTHONDONTWRITEBYTECODE=1 python3 "$(dirname "${BASH_SOURCE[0]}")/../tests/skill-scenarios/evaluate.py" counts)" || {
      echo "cannot count the probed skills' cases with tests/skill-scenarios/evaluate.py" >&2
      exit 2
    }
    missing=""
    wrong=""
    while IFS= read -r skill; do
      [[ -n "$skill" ]] || continue
      expected="$(awk -F'\t' -v s="$skill" '$1 == s { print $2 }' <<<"$counts")"
      [[ "$expected" =~ ^[1-9][0-9]*$ ]] || {
        echo "tests/skill-scenarios/evaluate.py gave no case count for $skill" >&2
        exit 2
      }
      # A result line has the skill, passed/total with total equal to that
      # count and passed <= total, and a model.
      found=0
      given=""
      while IFS= read -r line; do
        result="$(sed -nE "s/^[[:space:]]*[Pp][Rr][Oo][Bb][Ee]:[[:space:]]+${skill}[[:space:]]+([0-9]+)\/([0-9]+),[[:space:]]*[^[:space:]].*/\1 \2/p" <<<"$line")"
        [[ -n "$result" ]] || continue
        read -r passed total <<<"$result"
        [[ "${#passed}" -le 6 && "${#total}" -le 6 ]] || continue
        if [[ "$((10#$total))" -ne "$expected" ]]; then
          given+="  wrong total: $skill $((10#$total)), expected $expected, the cases a probe of $skill sends"$'\n'
        elif [[ "$((10#$passed))" -le "$((10#$total))" ]]; then
          found=1
          break
        fi
      done <<<"$body"
      if [[ "$found" -ne 1 ]]; then
        missing+="$skill"$'\n'
        wrong+="$given"
      fi
    done <<<"$needing"
    if [[ -z "$missing" ]]; then
      echo "the body carries a probe line for each probed skill the change touches"
    else
      failed=1
      {
        echo "The pull request changes a probed skill's files and the body has no probe line for it (R7):"
        sed 's/^/  needs a line: /' <<<"${missing%$'\n'}"
        [[ -z "$wrong" ]] || printf '%s' "$wrong"
        echo "Files changed:"
        sed -n '1,10p' <<<"$touched"
        cat <<'EOF'
Run the probe (tests/skill-scenarios/README.md), then add a line of its own
for each skill above, or this line for a change no probe can show, and save
the body; the check runs again:
  Probe: <skill> <passed>/<total>, <model>
  No probe: <reason>
EOF
      } >&2
    fi
  fi
fi

# R6. The mechanical triggers for a decision record. A path trigger is one
# pattern on a line of its own here; "would draw a why?" stays a review call.
decision_paths=(
  '^"?vendor\.lock\.json"?$'
)
if [[ "$#" -ge 2 ]]; then
  tripped=""
  for pattern in "${decision_paths[@]}"; do
    tripped+="$(grep -E -- "$pattern" <<<"$changed" || true)"$'\n'
  done
  if [[ "$#" -eq 3 ]]; then
    # A changed path whose first directory the base did not have.
    known=$'\n'"$base_dirs"$'\n'
    tripped+="$(while IFS= read -r path; do
      [[ "$path" == */* ]] || continue
      top="${path%%/*}"
      top="${top#\"}"
      [[ "$known" == *$'\n'"$top"$'\n'* ]] || echo "new top-level directory: $top"
    done <<<"$changed" | sort -u)"
  fi
  tripped="$(grep -v '^$' <<<"$tripped" || true)"
  if [[ -z "$tripped" ]]; then
    echo "no decision-record trigger"
  elif grep -Eiq '(^|[^[:alnum:]_])adr-[0-9]+([^[:alnum:]_]|$)' <<<"$body"; then
    echo "the body names the decision record"
  elif way_out 'no adr'; then
    echo "the body says why the change needs no decision record"
  else
    failed=1
    {
      echo "The pull request trips a decision-record trigger (R6):"
      sed 's/^/  /' <<<"$tripped"
      cat <<'EOF'
Name the decision record in the body (ADR-NNN, the issue that records it), or
add this line, then save it; the check runs again:
  No ADR: <reason>   (on a line of its own, for a change that decides nothing)
EOF
    } >&2
  fi
fi

exit "$failed"
