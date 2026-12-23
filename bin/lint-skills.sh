#!/usr/bin/env bash
set -euo pipefail

# Lint skills/*/SKILL.md so malformed skills are caught before they silently
# degrade triggering:
#   - SKILL.md exists (in a checkout, a directory holding only ignored files is
#     skipped: it is what a renamed skill leaves behind)
#   - no second SKILL.md below it in the skill's directory
#   - YAML frontmatter present and terminated (--- ... ---)
#   - `name` present and matching the directory name
#   - `description` present and <= MAX_DESC characters
#   - cross-skill relative links resolve
#   - no relative link leaves skills/ and vendor/
#   - STUB-marked skills must have disable-model-invocation: true
#   - a SKILL.md named in skills/word-ceilings.conf has no more words than its
#     ceiling (a skill that grows is raised there, with the reason)
# Plus: duplicate-name and vendor presence checks, JSON validation, and bash -n
# on every owned shell script.
# Used by .github/workflows/ci.yml and this repo's pre-commit.local.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
MAX_DESC=1024

fail=0
err() {
  echo "lint: $1: $2" >&2
  fail=1
}

# A renamed or removed skill can leave its directory on disk holding only
# ignored files, such as __pycache__ from earlier test runs. git status is clean
# there, so it is not a skill anyone is writing. Inside a work tree, a directory
# with no tracked file and no unignored untracked file is skipped. Outside one,
# every directory is checked as before: git ls-files prints nothing there, which
# would read as "empty". The checkout must be the work tree's top: a copy nested
# in another repository would otherwise be judged by that repository's ignores.
in_work_tree=0
[ "$(git -C "$SRC" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] &&
  [ -z "$(git -C "$SRC" rev-parse --show-prefix 2>/dev/null)" ] && in_work_tree=1

for dir in "$SRC"/skills/*/; do
  name="$(basename "$dir")"
  f="$dir/SKILL.md"
  if [ ! -f "$f" ]; then
    if [ "$in_work_tree" -eq 1 ] &&
      [ -z "$(git -C "$SRC" ls-files --cached --others --exclude-standard -- "skills/$name")" ]; then
      continue
    fi
    err "$name" "missing SKILL.md"
    continue
  fi

  # A skill directory holds one SKILL.md. Codex has listed one a level below
  # the top of a skill directory as a skill of its own (seen in 0.177.0), and
  # nothing here reads one, so a skill hidden at its top level could still put
  # a second skill in front of the model. An entry is found by its name on
  # disk, whatever it is and ignored or not, because the install copies the
  # whole directory; -H searches a skill directory that is itself a symlink,
  # which the install copies through. A symlinked directory further down is
  # not followed. A search that fails is an error: a directory that could not
  # be read is not one with nothing in it. A template for another repository
  # takes another name.
  if ! nested_found="$(find -H "${dir%/}" -mindepth 2 -name SKILL.md | sort)"; then
    err "$name" "could not be searched for a second SKILL.md, so the lint cannot say it holds one only"
  fi
  while IFS= read -r nested; do
    [ -n "$nested" ] || continue
    err "$name" "${nested#"${dir%/}/"} is a second SKILL.md; Codex has listed a nested one as a skill of its own and no check here reads one, so rename it or move it out of the skill"
  done <<<"$nested_found"

  if [ "$(head -1 "$f")" != "---" ]; then
    err "$name" "no YAML frontmatter (first line must be ---)"
    continue
  fi

  closed="$(awk 'NR==1 && $0=="---" {infm=1; next} infm && $0=="---" {print "yes"; exit}' "$f")"
  if [ "$closed" != "yes" ]; then
    err "$name" "frontmatter never terminated (missing closing ---)"
    continue
  fi

  fm="$(awk 'NR==1 && $0=="---" {infm=1; next} infm && $0=="---" {exit} infm' "$f")"
  fm_name="$(printf '%s\n' "$fm" | sed -n 's/^name:[[:space:]]*//p' | head -1)"
  desc="$(printf '%s\n' "$fm" | sed -n 's/^description:[[:space:]]*//p' | head -1)"

  [ -n "$fm_name" ] || err "$name" "frontmatter has no name"
  [ -n "$desc" ] || err "$name" "frontmatter has no description"
  if [ -n "$fm_name" ] && [ "$fm_name" != "$name" ]; then
    err "$name" "name \"$fm_name\" does not match directory name"
  fi
  if [ -n "$desc" ] && [ "${#desc}" -gt "$MAX_DESC" ]; then
    err "$name" "description is ${#desc} chars (max $MAX_DESC)"
  fi

  # A skill's effort is an override the loader applies as written; a typo
  # there is silently ignored and the skill runs at the session's level.
  skill_effort="$(printf '%s\n' "$fm" | sed -n 's/^effort:[[:space:]]*//p' | head -1)"
  case "$skill_effort" in
    '' | low | medium | high | xhigh | max) ;;
    *) err "$name" "effort \"$skill_effort\" is not low|medium|high|xhigh|max" ;;
  esac

  # Relative links between skills must resolve (to skills/ or vendor/).
  while IFS= read -r target; do
    [ -z "$target" ] && continue
    [ -d "$SRC/skills/$target" ] || [ -d "$SRC/vendor/$target" ] ||
      err "$name" "broken link ../$target/"
  done < <(grep -o '](\.\./[a-z0-9-]*/' "$f" 2>/dev/null | sed 's/](\.\.\///; s/\/$//' | sort -u || true)

  # A skill is installed as a copy of its own directory, beside the other
  # skills and nothing else from this repository, so a relative link that
  # climbs out of skills/ resolves in a checkout and names a file no skills
  # install carries. The path is read as written, from the skill's own
  # directory, and the disk is not consulted. Code is not set apart: the same
  # text in a fenced block or a code span fails too, because telling code
  # from prose means parsing Markdown, and each guess at that hid a link a
  # renderer shows. A destination spelled with a backslash escape, a
  # character entity or a percent-encoded dot is not seen.
  while IFS= read -r target; do
    err "$name" "link $target resolves outside skills/ and vendor/, which is all a skills install copies"
  done < <(awk '
    function outside(path,    seg, n, k, depth, top) {
      depth = 2
      top = "skills"
      n = split(path, seg, "/")
      for (k = 1; k <= n; k++) {
        if (seg[k] == "" || seg[k] == ".") continue
        if (seg[k] != "..") {
          if (depth++ == 0) top = seg[k]
        } else if (depth-- == 0) return 1
      }
      return depth == 0 || (top != "skills" && top != "vendor")
    }
    {
      line = $0
      while ((i = index(line, "](")) > 0) {
        line = substr(line, i + 2)
        dest = line
        sub(/^[ \t]+/, "", dest)
        if (sub(/^</, "", dest)) sub(/>.*/, "", dest)
        else sub(/[ \t)].*/, "", dest)
        if (dest ~ /^([A-Za-z][A-Za-z0-9+.-]*:|\/)/) continue
        path = dest
        sub(/[?#].*/, "", path)
        if (outside(path)) print dest
      }
    }' "$f" | sort -u)

  # A stub body must not be auto-invocable — half-fires are worse than nothing.
  if grep -qi 'STUB' "$f" && ! grep -q 'disable-model-invocation: true' <<<"$fm"; then
    err "$name" "marked STUB but model invocation is enabled"
  fi

  # Slash-only is a Claude Code key that Codex does not read. Codex hides a
  # skill from the model only when the skill ships agents/openai.yaml with
  # policy.allow_implicit_invocation: false, so the two must say the same
  # thing: a slash-only skill without it is offered to the model in every
  # Codex session.
  #
  # Neither side is interpreted. Codex parses the whole sidecar and drops it,
  # without a message, when anything in it is wrong, and then lists the skill:
  # a carriage return or a control byte inside a comment is enough. So each
  # side is accepted in one spelling, compared as bytes, and any other mention
  # of either key, in any letter case, is an error instead of a guess. A key
  # spelled with a YAML escape is not a mention, and the lint does not see it.
  slash_only=no
  case "$(LC_ALL=C grep -aic 'disable-model-invocation' <<<"$fm" || true)" in
    0) ;;
    1)
      if LC_ALL=C grep -aFxq 'disable-model-invocation: true' <<<"$fm"; then
        slash_only=yes
      elif ! LC_ALL=C grep -aFxq 'disable-model-invocation: false' <<<"$fm"; then
        slash_only=unknown
      fi
      ;;
    *) slash_only=unknown ;;
  esac
  if [ "$slash_only" = unknown ]; then
    err "$name" "the frontmatter may mention disable-model-invocation on one line only, written exactly \"disable-model-invocation: true\" or \"disable-model-invocation: false\"; the lint does not guess how Claude Code reads any other spelling"
  fi
  codex_hidden=no
  if [ -f "$dir/agents/openai.yaml" ]; then
    if cmp -s "$dir/agents/openai.yaml" <(printf 'policy:\n  allow_implicit_invocation: false\n'); then
      codex_hidden=yes
    elif LC_ALL=C grep -aiq 'allow_implicit_invocation' "$dir/agents/openai.yaml"; then
      codex_hidden=unknown
      err "$name" "agents/openai.yaml mentions allow_implicit_invocation but is not byte for byte the two lines \"policy:\" and \"  allow_implicit_invocation: false\". Codex drops a sidecar it cannot read without a message, and the lint does not guess which ones it can"
    fi
  fi
  if [ "$slash_only" = yes ] && [ "$codex_hidden" = no ]; then
    err "$name" "slash-only (disable-model-invocation: true) but agents/openai.yaml does not set policy.allow_implicit_invocation: false, so Codex offers it to the model"
  fi
  if [ "$slash_only" = no ] && [ "$codex_hidden" = yes ]; then
    err "$name" "agents/openai.yaml sets policy.allow_implicit_invocation: false but the frontmatter has no disable-model-invocation: true, so Claude Code offers it to the model"
  fi

  # "$0", "$1"... are argument slots to the skill loader: invoked with
  # arguments, "~$0.023/s" reached the model as "~Animate.023/s".
  while IFS=: read -r line hit; do
    err "$name" "line $line: \"$hit\" is replaced by a skill argument when the skill is invoked with arguments; write the amount without a digit after the dollar sign"
  done < <(grep -noE '\$[0-9]' "$f" || true)
done

# vendor/ is third-party: presence-only, no house conventions enforced.
for dir in "$SRC"/vendor/*/; do
  [ -f "$dir/SKILL.md" ] || err "vendor/$(basename "$dir")" "missing SKILL.md"
done

# A flat install target cannot represent duplicate names across owned and
# vendored skills without one silently replacing the other. The names are
# listed as the installer lists them (bin/skills-install.sh), from the
# directory globs: a glob follows a skill directory that is a symlink, which
# find does not descend into, so the two cannot disagree about such a tree
# (#412). Names that differ only in the case of an ASCII letter are one name
# on a filesystem that ignores case, as the macOS default does, so they count
# as duplicates and are reported with every spelling. Only this check folds
# case: the installer's own compares the names exactly (#498).
duplicate_names="$(
  for dir in "$SRC"/skills/*/ "$SRC"/vendor/*/; do
    [ -f "$dir/SKILL.md" ] || continue
    basename "$dir"
  done | LC_ALL=C sort | LC_ALL=C awk '
    {
      key = tolower($0)
      count[key]++
      if (!seen[$0]++) {
        spellings[key] = spellings[key] sep[key] $0
        sep[key] = ", "
      }
    }
    END { for (key in count) if (count[key] > 1) print spellings[key] }
  ' | LC_ALL=C sort
)"
if [ -n "$duplicate_names" ]; then
  while IFS= read -r name; do err "$name" "duplicate skill name"; done <<<"$duplicate_names"
fi

# Bundle wiring is checked in both directions, by line. Every owned skill must
# belong to at least one bundle, or an added skill silently installs under
# `all` and nowhere else. And every line must be one the installer reads: a
# bundle name it can match exactly, and a member that exists, as a skill under
# skills/ or vendor/ or as a bundle this file defines (`+<bundle>`). A removed
# skill leaves its bundle line behind, and skills-install.sh only warns about
# that, on the user's machine, where nobody reads a warning in a long install;
# an undefined +bundle it expands to nothing without a word. `all` is computed
# in skills-install.sh and never read from this file, so a line defining or
# including it is read by nothing.
bundles_file="$SRC/skills/bundles.conf"
if [ -f "$bundles_file" ]; then
  for dir in "$SRC"/skills/*/; do
    name="$(basename "$dir")"
    [ -f "$dir/SKILL.md" ] || continue
    grep -q "^[a-z0-9-]*|${name}\$" "$bundles_file" ||
      err "$name" "in no bundle (add a line to skills/bundles.conf)"
  done
  defined_bundles="$(grep -v '^[[:space:]]*#' "$bundles_file" | grep '|' | cut -d'|' -f1 | LC_ALL=C sort -u || true)"
  while IFS='|' read -r lineno bundle member; do
    where="skills/bundles.conf:$lineno"
    case "$bundle" in
      all) err "$where" "bundle \"all\" is computed by skills-install.sh; a line defining it is never read" ;;
      '' | *[!a-z0-9-]*) err "$where" "bundle name \"$bundle\" is not [a-z0-9-], so the installer never matches this line" ;;
    esac
    case "$member" in
      '') ;;
      '+all') err "$where" "bundle \"$bundle\" includes \"+all\", which is computed, not defined here, so the installer expands it to nothing" ;;
      '+'*)
        grep -qxF -- "${member#+}" <<<"$defined_bundles" ||
          err "$where" "bundle \"$bundle\" includes \"$member\", which no line defines"
        ;;
      *)
        [ -f "$SRC/skills/$member/SKILL.md" ] || [ -f "$SRC/vendor/$member/SKILL.md" ] ||
          err "$where" "bundle \"$bundle\" names \"$member\", which has no SKILL.md under skills/ or vendor/"
        ;;
    esac
  done < <(grep -n -v '^[[:space:]]*#' "$bundles_file" | grep '|' | sed 's/:/|/' || true)
else
  err "skills/bundles.conf" "missing"
fi

# Word ceilings: skills/word-ceilings.conf holds one `skill|ceiling|reason`
# line for each skill whose SKILL.md must not grow unnoticed. The count is
# `wc -w`. A raise is a change to this file, with its reason, so the pull
# request that grows a skill shows it in its diff.
ceilings_file="$SRC/skills/word-ceilings.conf"
if [ -f "$ceilings_file" ]; then
  while IFS='|' read -r lineno skill ceiling reason; do
    where="skills/word-ceilings.conf:$lineno"
    case "$ceiling" in
      '' | *[!0-9]*)
        err "$where" "\"$skill\" is not a skill|ceiling|reason line with a whole-number ceiling"
        continue
        ;;
    esac
    [ -n "${reason//[[:space:]]/}" ] || err "$where" "the ceiling for \"$skill\" has no reason; write skill|ceiling|reason"
    if [ ! -f "$SRC/skills/$skill/SKILL.md" ]; then
      err "$where" "ceiling names \"$skill\", which has no SKILL.md under skills/"
      continue
    fi
    count="$(wc -w <"$SRC/skills/$skill/SKILL.md" | tr -d ' ')"
    if [ "$count" -gt "$ceiling" ]; then
      err "$skill" "SKILL.md has $count words, over its ceiling of $ceiling in skills/word-ceilings.conf; raise the ceiling there with the reason, or move detail to a supporting file the skill links to"
    fi
  done < <(grep -n -v '^[[:space:]]*#' "$ceilings_file" | grep -v '^[0-9]*:[[:space:]]*$' | sed 's/:/|/' || true)
else
  err "skills/word-ceilings.conf" "missing"
fi

# Agents: agents/<name>.md must be a loadable subagent definition. A bad model
# alias or a non-numeric turn budget is silently ignored by the runtime, which
# is exactly how a cost control stops controlling anything.
for f in "$SRC"/agents/*.md; do
  [ -f "$f" ] || continue
  name="$(basename "$f" .md)"
  [ "$name" = README ] && continue
  if [ "$(head -1 "$f")" != "---" ]; then
    err "agents/$name" "no YAML frontmatter (first line must be ---)"
    continue
  fi
  fm="$(awk 'NR==1 && $0=="---" {infm=1; next} infm && $0=="---" {exit} infm' "$f")"
  # Claude Code ignores a frontmatter key it does not recognise without saying
  # so, which makes `maxturns:` a silent no-op and `MaxTurns:` a silent no-op
  # with a different spelling. Only the documented keys pass, each at most once.
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    case "$key" in
      name | description | model | effort | tools | disallowedTools | maxTurns | permissionMode | skills | memory | hooks | isolation | mcpServers | background | autoCompactWindow | color | codex-model | codex-effort) ;;
      *) err "agents/$name" "unknown frontmatter key \"$key\" (silently ignored by Claude Code)" ;;
    esac
  done < <(printf '%s\n' "$fm" | sed -n 's/^\([A-Za-z][A-Za-z0-9_-]*\):.*/\1/p')
  while IFS= read -r key; do
    [ -n "$key" ] && err "agents/$name" "frontmatter key \"$key\" appears more than once"
  done < <(printf '%s\n' "$fm" | sed -n 's/^\([A-Za-z][A-Za-z0-9_-]*\):.*/\1/p' | LC_ALL=C sort | uniq -d)
  fm_name="$(printf '%s\n' "$fm" | sed -n 's/^name:[[:space:]]*//p' | head -1)"
  desc="$(printf '%s\n' "$fm" | sed -n 's/^description:[[:space:]]*//p' | head -1)"
  model="$(printf '%s\n' "$fm" | sed -n 's/^model:[[:space:]]*//p' | head -1)"
  effort="$(printf '%s\n' "$fm" | sed -n 's/^effort:[[:space:]]*//p' | head -1)"
  turns="$(printf '%s\n' "$fm" | sed -n 's/^maxTurns:[[:space:]]*//p' | head -1)"
  # codex-model and codex-effort pin the native Codex role (model and
  # model_reasoning_effort); Claude Code ignores both.
  if grep -q '^codex-model:' <<<"$fm"; then
    codex_model="$(printf '%s\n' "$fm" | sed -n 's/^codex-model:[[:space:]]*//p' | head -1 | sed 's/[[:space:]]*$//')"
    [ -n "$codex_model" ] || err "agents/$name" "codex-model is empty: give a Codex model name or remove the key"
    # The renderer copies the value into TOML as written, so a quote or a
    # comment would become part of the model name (#386).
    case "$codex_model" in
      *[[:space:]\"\'#]*) err "agents/$name" "codex-model \"$codex_model\" contains whitespace, a quote or #: write the bare model name" ;;
    esac
  fi
  if grep -q '^codex-effort:' <<<"$fm"; then
    codex_effort="$(printf '%s\n' "$fm" | sed -n 's/^codex-effort:[[:space:]]*//p' | head -1 | sed 's/[[:space:]]*$//')"
    # The efforts both Codex models in use accept, checked by real runs on
    # Codex 0.179.0 against gpt-6-luna and gpt-6.1-sol (#386). The API also
    # names none and minimal; neither model accepts them.
    case "$codex_effort" in
      low | medium | high | xhigh | max) ;;
      *) err "agents/$name" "codex-effort \"$codex_effort\" is not low|medium|high|xhigh|max" ;;
    esac
  fi
  [ "$fm_name" = "$name" ] || err "agents/$name" "name \"$fm_name\" does not match file name"
  [ -n "$desc" ] || err "agents/$name" "frontmatter has no description"
  [ -n "$model" ] || err "agents/$name" "no model: pinning the model is the point of shipping an agent"
  case "$model" in
    '' | sonnet | opus | haiku | fable | inherit | claude-*) ;;
    *) err "agents/$name" "model \"$model\" is not an alias or a claude-* id" ;;
  esac
  case "$effort" in
    '' | low | medium | high | xhigh | max) ;;
    *) err "agents/$name" "effort \"$effort\" is not low|medium|high|xhigh|max" ;;
  esac
  case "$turns" in
    '' | *[!0-9]*) [ -z "$turns" ] || err "agents/$name" "maxTurns \"$turns\" is not an integer" ;;
  esac
done

# Every owned JSON document parses. find does not descend into a skill
# directory that is a symlink, and the installer copies through one, so each
# of those is named to find as a place to start, which -H follows. It is one
# search, so a directory find cannot read costs no other part of it (#498).
json_roots=("$SRC")
for dir in "$SRC"/skills/*/; do
  if [ -L "${dir%/}" ]; then json_roots+=("${dir%/}"); fi
done
while IFS= read -r json_file; do
  jq empty "$json_file" >/dev/null 2>&1 || err "${json_file#"$SRC/"}" "invalid JSON"
done < <(find -H "${json_roots[@]}" -path "$SRC/vendor" -prune -o -type f -name '*.json' -print)

# Every owned shell script parses, including extensionless Git hooks.
while IFS= read -r s; do
  [ -f "$s" ] || continue
  bash -n "$s" || err "$(basename "$s")" "syntax error"
done < <(find "$SRC/bin" "$SRC/tests" -type f \( -name '*.sh' -o -path '*/git-hooks/*' \) -print)

[ "$fail" -eq 0 ] || exit 1
echo "lint: all skills and agents OK"
