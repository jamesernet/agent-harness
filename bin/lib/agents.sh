# shellcheck shell=bash
# Canonical role bodies and their native representations. Claude metadata stays
# in the Markdown source; Codex resolves native model defaults and inherits
# parent permissions. A role may pin a Codex model and reasoning effort with
# codex-model and codex-effort in its frontmatter; no permission override is
# emitted here.

llmctx_agent_names() { # <source root> <provider>
  local root="$1" provider="$2" file name
  for file in "$root"/agents/*.md; do
    [[ -f "$file" ]] || continue
    name="$(basename "$file" .md)"
    [[ "$name" != README ]] || continue
    if [[ "$provider" == codex ]]; then
      case "$name" in reviewer | scout) ;; *) continue ;; esac
    fi
    printf '%s\n' "$name"
  done
}

llmctx_agent_render() { # <provider> <canonical Markdown file>
  local provider="$1" file="$2" name description body codex_model codex_effort
  if [[ "$provider" == claude ]]; then
    cat "$file"
    return
  fi
  [[ "$provider" == codex ]] || return 1
  name="$(basename "$file" .md)"
  description="$(awk 'NR == 1 { next } $0 == "---" { exit } /^description:/ { sub(/^description:[[:space:]]*/, ""); print }' "$file")"
  codex_model="$(awk 'NR == 1 { next } $0 == "---" { exit } /^codex-model:/ { sub(/^codex-model:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print }' "$file")"
  codex_effort="$(awk 'NR == 1 { next } $0 == "---" { exit } /^codex-effort:/ { sub(/^codex-effort:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print }' "$file")"
  body="$(awk 'NR == 1 { next } !body && $0 == "---" { body=1; next } body { if (!started && $0 == "") next; started=1; print }' "$file")"
  [[ -n "$description" && -n "$body" ]] || return 1
  # JSON-quoted strings are valid TOML basic strings. Prompt quotes and newlines
  # remain data, rather than becoming TOML fields or multiline-string fences.
  printf 'name = %s\n' "$(jq -nc --arg value "$name" '$value')"
  printf 'description = %s\n' "$(jq -nc --arg value "$description" '$value')"
  if [[ -n "$codex_model" ]]; then
    printf 'model = %s\n' "$(jq -nc --arg value "$codex_model" '$value')"
  fi
  if [[ -n "$codex_effort" ]]; then
    printf 'model_reasoning_effort = %s\n' "$(jq -nc --arg value "$codex_effort" '$value')"
  fi
  printf 'developer_instructions = %s\n' "$(jq -nc --arg value "$body" '$value')"
}

# Only regular manifests with complete ownership records authorize file changes.
llmctx_agent_manifest_entries() { # <manifest file>
  local manifest="$1"
  [[ -f "$manifest" && ! -L "$manifest" ]] || return 1
  jq -sce --arg owner "$LLMCTX_SKILL_MANAGED_BY" '
    select(length == 1) | .[0]
    | select(type == "object")
    | select(.schemaVersion == 1 and .managedBy == $owner)
    | .agents | select(type == "object")
    | select(all(to_entries[];
        (.key | test("^[A-Za-z0-9][A-Za-z0-9_.-]*$"))
        and (.value | if type != "object" then false
          elif (.contentHash | type) != "string" then false
          else .contentHash | test("^[0-9a-fA-F]{64}$") end)))
  ' "$manifest"
}
