#!/usr/bin/env bash
# Verify that what a repository DECLARES it needs actually resolves on this
# machine. Read-only, no network, no credentials.
#
# Why resolution and not credentials: a repo names an AWS profile, the profile
# is missing from ~/.aws/config here, and the first symptom is an opaque error
# from a command run twenty minutes later. Naming the gap costs a second.
# Whether the profile still has valid credentials only using it can tell you,
# and finding that out is a deploy, not a check.
#
# It never sources .envrc. Sourcing would run arbitrary code from the repo
# during a check, which is the one thing a check must not do.
#
#   agent-harness env check [repo]      findings, non-zero if any require attention
#   agent-harness env explain [repo]    the declaration, its target, and what is manual
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
TARGETS_DIR="$SRC/targets"
# shellcheck source=lib/policy.sh
source "$SCRIPT_DIR/lib/policy.sh"
# shellcheck source=lib/context-policy.sh
source "$SCRIPT_DIR/lib/context-policy.sh"

mode="${1:-check}"
# With no argument, the REPOSITORY the cwd is in, as explain.sh and
# repo-diff.sh resolve it -- not the cwd itself. The declaration lives at the
# root, and from a package subdirectory this used to print "no .llmctx.json in
# <subdir> -- nothing declared, nothing to check" and exit 0, which reads as a
# pass to anything that checks the exit code (#58). Outside any repository the
# cwd is still the answer: `env check` on a plain directory is meaningful. An
# explicit argument stays literal, because other scripts may rely on it.
if [[ -n "${2:-}" ]]; then
  root="$2"
  [[ -d "$root" ]] || {
    echo "env: not a directory: $root" >&2
    exit 2
  }
  root="$(cd "$root" && pwd)"
else
  root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi

failures=0
add() { # status key detail remediation
  printf '%-8s %-24s %s\n' "$1" "$2" "$3"
  [[ -n "${4:-}" ]] && printf '%*s fix: %s\n' 8 "" "$4"
  case "$1" in MISSING | CONFLICT) failures=$((failures + 1)) ;; esac
  return 0
}

policy_file="$root/.llmctx.json"
[[ -f "$policy_file" ]] || {
  echo "env: no .llmctx.json in $root — nothing declared, nothing to check"
  exit 0
}
command -v jq >/dev/null 2>&1 || {
  echo "env: jq is not installed" >&2
  exit 2
}
llmctx_policy_validate "$root" || {
  echo "env: $LLMCTX_POLICY_ERROR" >&2
  exit 2
}

declared() { jq -r "$1 // empty" "$policy_file"; }
list() { jq -r "$1 // [] | .[]" "$policy_file"; }

target="$(declared '.environment.target')"
[[ -n "$target" ]] || {
  echo "env: $root declares no environment — nothing to check"
  exit 0
}

target_file="$TARGETS_DIR/$target.conf"
[[ -f "$target_file" ]] || {
  add MISSING target "no such target: $target" \
    "add $TARGETS_DIR/$target.conf, or use one of: $(find "$TARGETS_DIR" -name '*.conf' -exec basename {} .conf \; | sort | tr '\n' ' ')"
  exit 1
}

# Read the target file without sourcing it, for the same reason .envrc is not
# sourced: a conf file is data.
field() { sed -n "s/^$1=//p" "$target_file" | head -1; }
split() { tr ',' '\n' <<<"${1:-}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;/^$/d'; }

description="$(field description)"
llmctx_context_policy_load "$root"
context_value() { jq -r "$1 // empty" <<<"$LLMCTX_CONTEXT_POLICY_JSON"; }

if [[ "$mode" == "explain" ]]; then
  echo "Repository: $root"
  echo "Target:     $target — $description"
  cloud="$(jq -r '.environment.cloud // {} | to_entries[] | "  \(.key) = \(.value)"' "$policy_file")"
  [[ -n "$cloud" ]] && {
    echo "Cloud identifiers (names, not credentials):"
    echo "$cloud"
  }
  for f in requires_cli optional_cli skills; do
    v="$(field "$f")"
    [[ -n "$v" ]] && printf '%-8s    %s\n' "${f%%_*}" "$(split "$v" | tr '\n' ' ')"
  done
  optional="$(field optional_secrets)"
  [[ -n "$optional" ]] && printf '%-8s    %s (this target may need; declare the ones you use)\n' "optional" "$(split "$optional" | tr '\n' ' ')"
  for key in secrets tools mcp; do
    values="$(list ".environment.$key" | tr '\n' ' ')"
    [[ -n "${values// /}" ]] && printf '%-8s    %s\n' "$key" "$values"
  done
  echo
  echo "Work-context file: $LLMCTX_CONTEXT_POLICY_STATE (machine-local llmctx.contextProfile)"
  [[ -z "$LLMCTX_CONTEXT_POLICY_ERROR" ]] || echo "  $LLMCTX_CONTEXT_POLICY_ERROR"
  echo "Still manual, and deliberately:"
  [[ -n "$(field onboard_hint)" ]] && echo "  onboard:  $(field onboard_hint)"
  [[ -n "$(field offboard_hint)" ]] && echo "  offboard: $(field offboard_hint)"
  echo
  echo "Values behind these names live in a vault, and the binding between them"
  echo "lives in workstation. Everything above is a name the validator has"
  echo "checked carries no scheme (://), no @ and no known credential shape."
  exit 0
fi

add OK target "$target — $description" ""

# A resolved name is not evidence of read-only access. The private context
# attests the allowed ambient profile and code-egress policy. Missing policy
# must not look like a successful check for AWS or MCP declarations.
aws_profile="$(declared '.environment.cloud.awsProfile')"
mcp_count="$(jq '.environment.mcp // [] | length' "$policy_file")"
if [[ "$LLMCTX_CONTEXT_POLICY_STATE" == invalid ]]; then
  add CONFLICT context:policy "$LLMCTX_CONTEXT_POLICY_ERROR" "correct the machine-local llmctx.contextProfile binding"
elif [[ "$LLMCTX_CONTEXT_POLICY_STATE" == absent && (-n "$aws_profile" || "$mcp_count" -gt 0) ]]; then
  add MISSING context:policy "AWS and MCP declarations need a work-context file" \
    "git config --local llmctx.contextProfile /absolute/path/to/private-context.toml"
elif [[ "$LLMCTX_CONTEXT_POLICY_STATE" == loaded ]]; then
  add OK context:policy "loaded from machine-local llmctx.contextProfile" ""
  if [[ -n "$aws_profile" ]]; then
    read_profile="$(context_value '.awsReadProfile')"
    write_profile="$(context_value '.awsWriteProfile')"
    if [[ -z "$read_profile" ]]; then
      add MISSING aws:ambient-policy "context declares no read-only ambient AWS profile" "declare cloud.aws_profile in the private context"
    elif [[ "$aws_profile" == "$write_profile" || "$aws_profile" != "$read_profile" ]]; then
      add CONFLICT aws:ambient-policy "repository AWS profile is not the context's read-only ambient profile" "use the context's cloud.aws_profile; keep step-up profiles out of repository defaults"
    else
      add OK aws:ambient-policy "matches the context's declared read-only profile; IAM permissions are not verified" ""
    fi
  fi
  if [[ "$mcp_count" -gt 0 ]]; then
    if [[ "$(jq '.allowCodeEgress' <<<"$LLMCTX_CONTEXT_POLICY_JSON")" == false || "$(jq '.agentsAllowed' <<<"$LLMCTX_CONTEXT_POLICY_JSON")" == false ]]; then
      add CONFLICT mcp:policy "context prohibits code egress or agent use; MCP entries cannot be approved" "remove MCP declarations and review this context's permitted local workflow"
    elif [[ "$(jq '.allowCodeEgress' <<<"$LLMCTX_CONTEXT_POLICY_JSON")" != true ]]; then
      add MISSING mcp:policy "context has no explicit code-egress policy" "declare ai.allow_code_egress in the private context"
    else
      add OK mcp:policy "context permits code egress; server registration and permissions are not verified" ""
    fi
  fi
fi

# Required environment variable NAMES must appear in the declaration. This
# checks the declaration is complete, not that a value is set: a value set in
# this shell says nothing about a fresh clone.
declared_env="$(jq -r '.environment.cloud // {} | keys[]' "$policy_file" | tr '\n' ' ')"
while IFS= read -r want; do
  case "$want" in
    AWS_PROFILE) key=awsProfile ;;
    AWS_REGION) key=awsRegion ;;
    CLOUDFLARE_ACCOUNT_ID) key=cloudflareAccount ;;
    *)
      # No guessing: the name itself is UPPER_SNAKE, which the validator
      # rejects as a cloud key, so hinting it would send the user in a loop.
      add CONFLICT "env:$want" "target $target requires $want, which has no .environment.cloud key mapping" \
        "map $want to a camelCase cloud key in bin/env-check.sh"
      continue
      ;;
  esac
  if [[ " $declared_env " == *" $key "* ]]; then
    add OK "env:$want" "declared as cloud.$key" ""
  else
    add MISSING "env:$want" "$target requires it; not declared" \
      "add \"$key\" to .environment.cloud in .llmctx.json"
  fi
done < <(split "$(field requires_env)")

# AWS profile resolution. The CI exemption is measured, not theoretical: a
# runner authenticates with OIDC and has no ~/.aws/config at all, so a declared
# profile cannot resolve there and is not meant to. Only the missing-FILE case
# is exempt — where a config exists, the profile is still checked.
aws_profile="$(declared '.environment.cloud.awsProfile')"
if [[ -n "$aws_profile" ]]; then
  if [[ ! -f "$HOME/.aws/config" ]]; then
    if [[ -n "${CI:-}" ]]; then
      add OK "aws:$aws_profile" "CI — no ~/.aws/config; resolves at deploy time, not here" ""
    else
      add MISSING "aws:$aws_profile" "declared but ~/.aws/config does not exist" \
        "create it, or drop awsProfile from the declaration"
    fi
  # -F and -x: the profile name is data, not a pattern. As a regex, an
  # awsProfile of ".*" reported OK against a config holding only unrelated
  # profiles.
  elif grep -qxF -e "[$aws_profile]" -e "[profile $aws_profile]" "$HOME/.aws/config"; then
    add OK "aws:$aws_profile" "configured in ~/.aws/config" ""
  else
    add MISSING "aws:$aws_profile" "declared but not present in ~/.aws/config" \
      "add the AWS profile, or correct the name in .llmctx.json"
  fi
fi

# Cloudflare account id must agree with wrangler's, where a wrangler config
# exists. Two sources of truth for one account is how a deploy lands in the
# wrong one.
cf_account="$(declared '.environment.cloud.cloudflareAccount')"
if [[ -n "$cf_account" ]]; then
  wrangler_file=""
  for candidate in wrangler.jsonc wrangler.json wrangler.toml; do
    [[ -f "$root/$candidate" ]] && wrangler_file="$root/$candidate" && break
  done
  # Extract wrangler's account id and compare it exactly. The first version
  # was `grep -q "$cf_account"`: unanchored, not fixed-string, and with the
  # declared value reaching grep as a pattern. Measured consequences —
  # cloudflareAccount "-r" made grep read stdin and the check hung; "." matched
  # any non-empty file; and an id mentioned in a migration comment reported
  # agreement with the account the project had moved away from, which is
  # precisely the confusion this check exists to catch.
  found=""
  if [[ -n "$wrangler_file" ]]; then
    case "$wrangler_file" in
      *.toml) found="$(sed -n 's/^[[:space:]]*account_id[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$wrangler_file" | head -1)" ;;
      *) found="$(sed -n 's/.*"account_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$wrangler_file" | head -1)" ;;
    esac
  fi
  if [[ -z "$wrangler_file" ]]; then
    add OK "cloudflare:account" "declared; no wrangler config to disagree with" ""
  elif [[ -z "$found" ]]; then
    add OK "cloudflare:account" "declared; $(basename "$wrangler_file") sets no account_id" ""
  elif [[ "$found" == "$cf_account" ]]; then
    add OK "cloudflare:account" "agrees with $(basename "$wrangler_file")" ""
  else
    add CONFLICT "cloudflare:account" "declared id is absent from $(basename "$wrangler_file")" \
      "make them agree; a deploy uses wrangler's, not the declaration's"
  fi
fi

while IFS= read -r cli; do
  if command -v "$cli" >/dev/null 2>&1; then
    add OK "cli:$cli" "on PATH" ""
  else
    add MISSING "cli:$cli" "$target requires it" "install $cli"
  fi
done < <(split "$(field requires_cli)")

while IFS= read -r file; do
  if [[ -e "$root/$file" ]]; then
    add OK "file:$file" "present" ""
  else
    add MISSING "file:$file" "expected for target $target" \
      "add it, or reconsider whether $target is the right target"
  fi
done < <(split "$(field check_files)")

# Secrets come from the PROJECT's declaration, not the target's. A target lists
# what its kind of destination may need; only the project knows which of those
# it actually uses, and checking the target's list produces a false finding for
# every Pages site that deploys on push and holds no token.
#
# Checked by NAME only: in the gitignored local file, then by asking the
# machine's llmctx.secretBoundCommand where one is configured. The value is
# never read, printed, or compared.
# The comment above and the fix text both say "the gitignored local file", so
# check that it is one. A committed .envrc.local would otherwise pass this
# section while being exactly the thing the section exists to prevent.
if [[ -f "$root/.envrc.local" ]] && git -C "$root" ls-files --error-unmatch .envrc.local >/dev/null 2>&1; then
  add CONFLICT "secret:storage" ".envrc.local is tracked by git" \
    "git rm --cached .envrc.local and add it to .gitignore; then rotate anything it held"
fi

# A machine layer may bind names somewhere other than .envrc.local (#189). It
# answers by exit status alone, for one name at a time; what it prints is
# discarded, and its stdin is /dev/null so it cannot consume the names list. The
# key is read from GLOBAL config only, so a repository cannot choose what runs;
# it is read as the checked repository, with inherited Git pointers dropped, so
# a conditional include applies to that repository.
set +e
bound_command="$(
  while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
  git -C "$root" config --global --includes --path --get llmctx.secretBoundCommand 2>/dev/null
)"
bound_read=$?
set -e
# A configured command that cannot be used is reported for every name, never
# taken as "not configured": git config exits 1 for an absent key and only
# that. Only an absolute path: a relative one resolves against the cwd and a
# bare name against PATH, and the cwd is usually the repository being checked.
bound_error=""
bound_fix=""
if [[ "$bound_read" -ne 0 && "$bound_read" -ne 1 ]]; then
  bound_command=""
  bound_error="llmctx.secretBoundCommand could not be read (git config exit $bound_read)"
  bound_fix="git config --global --get llmctx.secretBoundCommand names the problem"
elif [[ -n "$bound_command" && "$bound_command" != /* ]]; then
  bound_error="llmctx.secretBoundCommand is not an absolute path"
  bound_fix="git config --global llmctx.secretBoundCommand /absolute/path/to/command"
fi

while IFS= read -r secret; do
  if [[ -f "$root/.envrc.local" ]] && grep -qE "^[[:space:]]*(export[[:space:]]+)?$(printf '%s' "$secret" | sed 's/[^A-Z0-9_]//g')=" "$root/.envrc.local"; then
    add OK "secret:$secret" "bound in .envrc.local" ""
  elif [[ -n "${CI:-}" ]]; then
    add OK "secret:$secret" "CI — supplied by the runner, not bound here" ""
  elif [[ -n "$bound_error" ]]; then
    add MISSING "secret:$secret" "$target needs it; $bound_error" "$bound_fix"
  else
    # Exit 1 is "not bound", and so is having no command to ask.
    answer=1
    if [[ -n "$bound_command" ]]; then
      # Not `cmd || answer=$?`: under set -e, bash 3.2 reports a command that
      # cannot be found or executed as 1 there, which reads as "not bound".
      set +e
      "$bound_command" "$root" "$secret" </dev/null >/dev/null 2>&1
      answer=$?
      set -e
    fi
    case "$answer" in
      0) add OK "secret:$secret" "bound by the machine layer" "" ;;
      1) add MISSING "secret:$secret" "$target needs it; no binding found" \
        "bind it in .envrc.local from the vault; never commit the value" ;;
      *) add MISSING "secret:$secret" "$target needs it; llmctx.secretBoundCommand failed (exit $answer)" \
        "make the command answer 0 (bound) or 1 (not bound) for <repository root> <NAME>" ;;
    esac
  fi
done < <(list '.environment.secrets')

echo
if ((failures > 0)); then
  echo "Result: $failures finding(s) require attention"
  exit 1
fi
echo "Result: environment resolves"
