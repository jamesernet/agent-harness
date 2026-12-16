# shellcheck shell=bash
# Canonical role bodies and their native representations. Claude metadata stays
# in the Markdown source; Codex resolves native model defaults and inherits
# parent permissions. No model or permission override is emitted here.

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
  local provider="$1" file="$2" name description body
  if [[ "$provider" == claude ]]; then
    cat "$file"
    return
  fi
  [[ "$provider" == codex ]] || return 1
  name="$(basename "$file" .md)"
  description="$(awk 'NR == 1 { next } $0 == "---" { exit } /^description:/ { sub(/^description:[[:space:]]*/, ""); print }' "$file")"
  body="$(awk 'NR == 1 { next } !body && $0 == "---" { body=1; next } body { if (!started && $0 == "") next; started=1; print }' "$file")"
  [[ -n "$description" && -n "$body" ]] || return 1
  # JSON-quoted strings are valid TOML basic strings. Prompt quotes and newlines
  # remain data, rather than becoming TOML fields or multiline-string fences.
  printf 'name = %s\n' "$(jq -nc --arg value "$name" '$value')"
  printf 'description = %s\n' "$(jq -nc --arg value "$description" '$value')"
  printf 'developer_instructions = %s\n' "$(jq -nc --arg value "$body" '$value')"
}
