# shellcheck shell=bash
# llmctx-hook: context-policy.sh from jamesernet/agent-harness
# shellcheck disable=SC2034 # results are consumed by callers that source this library
# Machine-local binding, also usable from a path-scoped Git include. This
# library reads only an explicit file; it never scans workstation or sources it.

# Runs git with the repository-local variables (GIT_DIR and the rest) cleared,
# so a hook or shell that inherited another repository's cannot change which
# binding is read.
llmctx_context_policy_git() { # <root> <git arguments...>
  local root="$1" variable
  shift
  (
    while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
    git -C "$root" "$@" 2>/dev/null
  )
}

llmctx_context_policy_load() {
  local root="$1" file raw rc=0
  LLMCTX_CONTEXT_POLICY_STATE=absent
  LLMCTX_CONTEXT_POLICY_ERROR=""
  LLMCTX_CONTEXT_POLICY_JSON='{}'
  local unreadable="cannot read llmctx.contextProfile: git config failed"
  # The raw value comes first. Exit 1 is an unset key. Any other failure, such
  # as a config file git cannot parse, is a binding that cannot be read.
  raw="$(llmctx_context_policy_git "$root" config --get llmctx.contextProfile)" || rc=$?
  [[ $rc -eq 1 ]] && return 0
  if [[ $rc -ne 0 ]]; then
    LLMCTX_CONTEXT_POLICY_STATE=invalid
    LLMCTX_CONTEXT_POLICY_ERROR="$unreadable"
    return 0
  fi
  LLMCTX_CONTEXT_POLICY_STATE=invalid
  if [[ "$raw" == ":(optional)"* ]]; then
    # git skips an :(optional) value whose file is missing, and returns an
    # earlier value from a wider scope, or none (#824). The last value is still
    # the binding, and its file has gone, so expand it here and require it.
    file="$(llmctx_context_policy_git "$root" -c "llmctx.contextprofileoptional=${raw#":(optional)"}" \
      config --path --get llmctx.contextprofileoptional)" || {
      LLMCTX_CONTEXT_POLICY_ERROR="$unreadable"
      return 0
    }
    if [[ "$file" == /* && ! -f "$file" ]]; then
      LLMCTX_CONTEXT_POLICY_ERROR="llmctx.contextProfile is an :(optional) path whose file is missing"
      return 0
    fi
  else
    # A path git cannot expand, such as an unknown ~user, fails here.
    file="$(llmctx_context_policy_git "$root" config --path --get llmctx.contextProfile)" || {
      LLMCTX_CONTEXT_POLICY_ERROR="$unreadable"
      return 0
    }
  fi
  if [[ "$file" != /* || ! -f "$file" ]]; then
    LLMCTX_CONTEXT_POLICY_ERROR="llmctx.contextProfile must name an existing absolute TOML path"
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    LLMCTX_CONTEXT_POLICY_ERROR="reading a work-context file requires Python 3.11 or newer"
    return 0
  fi
  if ! LLMCTX_CONTEXT_POLICY_JSON="$(
    python3 - "$file" 2>/dev/null <<'PYTHON'
import json
import re
import sys

try:
    import tomllib
except ImportError:
    sys.exit("reading a work-context file requires Python 3.11 or newer")


def load(path):
    with open(path, "rb") as stream:
        data = tomllib.load(stream)
    for section in ("context", "cloud", "aws", "ai"):
        if section in data and not isinstance(data[section], dict):
            raise ValueError(f"{section} must be a table")

    def name(section, key):
        value = data.get(section, {}).get(key)
        if value is not None and (
            not isinstance(value, str)
            or re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", value) is None
        ):
            raise ValueError(f"{section}.{key} must be a plain identifier")
        return value

    def flag(key):
        value = data.get("ai", {}).get(key)
        if value is not None and type(value) is not bool:
            raise ValueError(f"ai.{key} must be a boolean")
        return value

    def profile(canonical, legacy):
        current = name("cloud", canonical)
        old = name("aws", legacy)
        if current is not None and old is not None and current != old:
            raise ValueError("canonical and legacy AWS policy disagree")
        return current if current is not None else old

    read = profile("aws_profile", "default_profile")
    write = profile("aws_write_profile", "write_profile")
    if read is not None and read == write:
        raise ValueError("read and write AWS profiles must differ")
    return {
        "contextId": name("context", "id"),
        "awsReadProfile": read,
        "awsWriteProfile": write,
        "allowCodeEgress": flag("allow_code_egress"),
        "agentsAllowed": flag("agents_allowed"),
    }


try:
    print(json.dumps(load(sys.argv[1])))
except (OSError, ValueError, IndexError):
    # A parser error can quote source text. Never echo private TOML contents.
    sys.exit("work-context file is unreadable or invalid; check its TOML and field types")
PYTHON
  )"; then
    LLMCTX_CONTEXT_POLICY_ERROR="work-context file is unreadable or invalid; Python 3.11+ and valid TOML fields are required"
    LLMCTX_CONTEXT_POLICY_JSON='{}'
    return 0
  fi
  LLMCTX_CONTEXT_POLICY_STATE=loaded
}
