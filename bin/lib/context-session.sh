# shellcheck shell=bash
# llmctx-hook: context-session.sh from jamesernet/agent-harness
# Read the same explicit policy as env check. No AWS command or credential file
# is opened. An installed hook finds its libraries beside itself.
llmctx_context_session_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$llmctx_context_session_lib/llmctx-context-policy.sh" ]]; then
  # shellcheck source=context-policy.sh
  source "$llmctx_context_session_lib/llmctx-context-policy.sh"
else
  # shellcheck source=context-policy.sh
  source "$llmctx_context_session_lib/context-policy.sh"
fi

llmctx_context_session_message() (
  local root="$1" variable read_profile issues="" active
  # A hook's inherited Git directory must not select another repo's policy.
  while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
  llmctx_context_policy_load "$root"
  [[ "$LLMCTX_CONTEXT_POLICY_STATE" != absent ]] || return 0
  if [[ "$LLMCTX_CONTEXT_POLICY_STATE" == invalid ]]; then
    printf 'The session work context could not be checked. %s\n' "$LLMCTX_CONTEXT_POLICY_ERROR"
    return 0
  fi
  read_profile="$(jq -r '.awsReadProfile // empty' <<<"$LLMCTX_CONTEXT_POLICY_JSON")"
  active="${AWS_PROFILE:-}"
  if [[ -n "$read_profile" ]]; then
    if [[ "$active" != "$read_profile" ]]; then
      issues="AWS_PROFILE does not match the context's declared read-only ambient profile ($read_profile)."
    fi
    if [[ -n "${AWS_DEFAULT_PROFILE:-}" && "${AWS_DEFAULT_PROFILE}" != "$read_profile" ]]; then
      issues="${issues}${issues:+$'\n'}AWS_DEFAULT_PROFILE selects another AWS profile."
    fi
  elif [[ -n "$active" && "$active" != __workstation_unbound__ ]] || [[ -n "${AWS_DEFAULT_PROFILE:-}" && "${AWS_DEFAULT_PROFILE}" != __workstation_unbound__ ]]; then
    issues="This context declares no ambient AWS profile, but the session selects one."
  fi
  for variable in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_SECURITY_TOKEN AWS_WEB_IDENTITY_TOKEN_FILE AWS_ROLE_ARN AWS_ROLE_SESSION_NAME AWS_CONTAINER_CREDENTIALS_RELATIVE_URI AWS_CONTAINER_CREDENTIALS_FULL_URI AWS_CONTAINER_AUTHORIZATION_TOKEN AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE; do
    if [[ -n "${!variable:-}" ]]; then
      issues="${issues}${issues:+$'\n'}$variable is set and can override isolation by AWS profile."
    fi
  done
  if [[ -n "${AWS_CONFIG_FILE:-}" && "$AWS_CONFIG_FILE" != "$HOME/.aws/config" ]]; then
    issues="${issues}${issues:+$'\n'}AWS_CONFIG_FILE selects a non-default configuration."
  fi
  if [[ -n "${AWS_SHARED_CREDENTIALS_FILE:-}" && "$AWS_SHARED_CREDENTIALS_FILE" != /dev/null ]]; then
    issues="${issues}${issues:+$'\n'}AWS_SHARED_CREDENTIALS_FILE enables a separate credential source."
  fi
  [[ -n "$issues" ]] || return 0
  printf '%s\n\n%s\n' "$issues" \
    'Clear credential overrides and reload the owner-approved context environment before continuing. This is a startup notice, not an execution boundary; IAM permissions and live credentials were not verified.'
)

# R10: environment variables whose names look like a production credential.
# Only names are read, never a value, so a live key under an ordinary name goes
# unreported. A name matches when one of these words is a whole underscore-
# separated part of it, in any case: STRIPE_LIVE_KEY, db_prod_url.
llmctx_production_name_words=(LIVE PROD PRODUCTION)
llmctx_production_names_message() (
  local name word found=""
  shopt -s nocasematch
  while IFS= read -r name; do
    for word in "${llmctx_production_name_words[@]}"; do
      if [[ "_${name}_" == *"_${word}_"* ]]; then
        found="${found}${found:+, }$name"
        break
      fi
    done
  done < <(compgen -e | LC_ALL=C sort)
  [[ -n "$found" ]] || return 0
  printf '%s\n' "These environment variables are named like production credentials: $found. R10 asks an agent session for test-mode or task-scoped keys: unset them, or confirm with the person before using one. Only names were checked; no value was read."
)
