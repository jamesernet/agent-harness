# shellcheck shell=bash
# llmctx-hook: policy.sh from jamesernet/agent-harness
# shellcheck disable=SC2034 # resolved values are consumed by scripts that source this library

# Shared agent-harness repository policy resolution. Source this file; it does not
# execute anything on its own. Compatible with the Bash 3.2 shipped by macOS.
#
# The six keys this file resolves (profile, branchPolicy, protectedBranches,
# irreversiblePolicy, outwardPolicy, mergePolicy) are read from repo-local
# config with `git config --local --get`, which reads `.git/config` alone: it
# follows no `include` or `includeIf`, and never reads a worktree's
# `config.worktree`. That is on purpose (#399), the same rule the outward gate
# applies to grants. The outward gate asks before a `git config` write to
# outwardPolicy or protectedBranches, and before an Edit or Write of
# `.git/config`; a value read from an included file a session can edit freely
# would get round both. Global config is still read with `--includes`; #399
# left that tier as it was. `llmctx.contextProfile` (lib/context-policy.sh) is
# the deliberate exception: it is read from every scope, so that a whole tree
# can share one context profile through a conditional include.

LLMCTX_POLICY_SCHEMA_VERSION=1
LLMCTX_POLICY_ERROR=""
# The protected list where no source names one. The only place it is written
# (#484): every reader takes the list from this library.
LLMCTX_PROTECTED_DEFAULT="main master"

llmctx_policy_error() {
  LLMCTX_POLICY_ERROR="$1"
  return 1
}

llmctx_policy_root() {
  git rev-parse --show-toplevel 2>/dev/null
}

llmctx_policy_file() {
  printf '%s/.llmctx.json\n' "$1"
}

# The part of the file the branch rule is decided from: that it parses, its
# schemaVersion, and profile, branchPolicy and protectedBranches. Nothing else
# belongs here. llmctx_policy_resolve_branch validates this much and no more,
# so a key added to the file later cannot switch the branch gate off (#323);
# every other key is checked by llmctx_policy_validate below.
llmctx_policy_validate_branch() {
  local root="$1" file schema profile branch_policy invalid_branch
  file="$(llmctx_policy_file "$root")"
  LLMCTX_POLICY_ERROR=""
  [[ -f "$file" ]] || return 0

  command -v jq >/dev/null 2>&1 || {
    llmctx_policy_error "cannot read $file: jq is not installed"
    return 1
  }
  jq empty "$file" >/dev/null 2>&1 || {
    llmctx_policy_error "invalid JSON: $file"
    return 1
  }

  schema="$(jq -r '.schemaVersion // empty' "$file")"
  [[ "$schema" == "$LLMCTX_POLICY_SCHEMA_VERSION" ]] || {
    llmctx_policy_error "unsupported schemaVersion in $file: ${schema:-missing}"
    return 1
  }

  profile="$(jq -r '.profile // empty' "$file")"
  case "$profile" in
    "" | personal | client) ;;
    *)
      llmctx_policy_error "invalid profile in $file: $profile"
      return 1
      ;;
  esac

  branch_policy="$(jq -r '.branchPolicy // empty' "$file")"
  case "$branch_policy" in
    "" | off | remind | ask | deny) ;;
    *)
      llmctx_policy_error "invalid branchPolicy in $file: $branch_policy"
      return 1
      ;;
  esac

  invalid_branch="$(jq -r '
    if has("protectedBranches") and
       ((.protectedBranches | type) != "array" or
        (.protectedBranches | length) == 0 or
        any(.protectedBranches[]; type != "string" or length == 0))
    then "invalid" else "" end
  ' "$file")"
  [[ -z "$invalid_branch" ]] || {
    llmctx_policy_error "protectedBranches must be a non-empty string array in $file"
    return 1
  }
}

llmctx_policy_validate() {
  local root="$1" file irreversible_policy outward_policy merge_policy invalid_environment
  llmctx_policy_validate_branch "$root" || return 1
  file="$(llmctx_policy_file "$root")"
  [[ -f "$file" ]] || return 0

  irreversible_policy="$(jq -r '.irreversiblePolicy // empty' "$file")"
  # Composite resolution defers this key, like outwardPolicy, so invalid
  # irreversible settings cannot disable an independently valid branch rule.
  case "${LLMCTX_POLICY_IRREVERSIBLE_LATER:-}:$irreversible_policy" in
    1:* | : | :off | :remind | :ask | :deny) ;;
    *)
      llmctx_policy_error "invalid irreversiblePolicy in $file: $irreversible_policy"
      return 1
      ;;
  esac

  # llmctx_policy_resolve skips this one check (see there): a bad outwardPolicy
  # must not fail the composite resolve.
  outward_policy="$(jq -r '.outwardPolicy // empty' "$file")"
  case "${LLMCTX_POLICY_OUTWARD_LATER:-}:$outward_policy" in
    1:* | : | :off | :remind | :ask | :deny) ;;
    *)
      llmctx_policy_error "invalid outwardPolicy in $file: $outward_policy"
      return 1
      ;;
  esac

  # mergePolicy is validated here, loudly, although no hook reads it: a
  # repository that misspells what a session may do with a finished pull
  # request should hear about it from `repo diff` rather than have the value
  # silently ignored by the skill that was meant to obey it.
  merge_policy="$(jq -r '.mergePolicy // empty' "$file")"
  case "$merge_policy" in
    "" | hold | review-and-merge | queue) ;;
    *)
      llmctx_policy_error "invalid mergePolicy in $file: $merge_policy"
      return 1
      ;;
  esac

  # environment: what a project needs to run and deploy, declared by NAME.
  #
  # Every string in this block is constrained, not just `secrets`. The first
  # version checked `secrets` alone, which let a vault path sit in
  # `cloud.awsProfile`, an SSO start URL in `cloud`, and a key id in `tools` —
  # all accepted, then printed back by `llmctx env explain` under a line
  # reading "Nothing here is a credential". The whole reason an environment
  # block is safe to commit to a repository a client can read is that this
  # function keeps credentials out of it, so the constraint has to cover every
  # field a caller might reach for, and `cloud` is where `vaultPath` looks
  # natural.
  #
  # Two layers. Shape rejects anything that is not a plain identifier, which
  # kills references and URLs outright. The credential denylist then catches
  # what is shaped like a name but is not one: an access key id and a live
  # secret key both match [A-Za-z0-9._-]+ perfectly well.
  #
  # Keys under `cloud` get both layers explicitly. [.. | strings] yields no
  # object keys, so the denylist below never sees them, and `env explain`
  # prints a key beside its value: {"vault://op/item":"acme"} was accepted.
  #
  # Type checks run BEFORE pattern checks throughout. jq's test() raises on a
  # non-string, the error goes to stderr, the capture comes back empty and the
  # emptiness test then reads as success — so an unguarded test() does not fail
  # closed, it fails open, and {"op":"vault://x"} was accepted as a secret name.
  #
  # Name patterns are anchored with \A...\z, not ^...$: in jq's regex engine $
  # also matches before a final newline, so "FOO\n" passed as a plain name.
  invalid_environment="$(jq -r '
    def cred: test("://|@|-----BEGIN|\\b(AKIA|ASIA)[0-9A-Z]{16}\\b|^(sk|rk|pk)-[a-zA-Z]|^ghp_|^gho_|^github_pat_|^xox[baprs]-|^AIza[0-9A-Za-z_-]{20}");
    def allstrings: [.. | strings];
    if (has("environment") | not) then ""
    elif (.environment | type) != "object" then "environment must be an object"
    elif (.environment | has("target") | not) or (.environment.target == "") then "environment.target is required"
    elif (.environment.target | type) != "string" then "environment.target must be a string"
    elif (.environment.target | test("\\A[a-z0-9][a-z0-9-]*\\z") | not)
      then "environment.target must be a lowercase slug"

    elif (.environment | has("cloud")) and ((.environment.cloud | type) != "object")
      then "environment.cloud must be an object"
    elif [(.environment.cloud // {}) | keys[] | select((test("\\A[A-Za-z][A-Za-z0-9]*\\z") | not) or cred)] | length > 0
      then "environment.cloud keys must be plain identifiers such as awsProfile, never a reference, a URL or a credential"
    elif [(.environment.cloud // {}) | to_entries[] | select((.value | type) != "string")] | length > 0
      then "environment.cloud values must be strings"
    elif [(.environment.cloud // {}) | to_entries[] | select(.value == "" or (.value | test("\\A[A-Za-z0-9][A-Za-z0-9._-]*\\z") | not))] | length > 0
      then "environment.cloud values must be plain identifiers: a profile name, region or account id, never a reference or a URL"

    elif [(.environment.secrets // []), (.environment.tools // []), (.environment.mcp // [])
          | select(type != "array")] | length > 0
      then "environment.secrets, .tools and .mcp must be arrays"
    elif [(.environment.secrets // [])[], (.environment.tools // [])[], (.environment.mcp // [])[]
          | select(type != "string")] | length > 0
      then "environment.secrets, .tools and .mcp must contain strings"
    elif [(.environment.secrets // [])[] | select(test("://"))] | length > 0
      then "environment.secrets must not contain references; the binding between a name and its value lives in workstation"
    elif [(.environment.secrets // [])[] | select(test("\\A[A-Z][A-Z0-9_]*\\z") | not)] | length > 0
      then "environment.secrets must be environment variable NAMES, not values"
    elif [(.environment.tools // [])[], (.environment.mcp // [])[] | select(test("\\A[a-z0-9][a-z0-9._-]*\\z") | not)] | length > 0
      then "environment.tools and .mcp must be plain names"
    elif (.environment | has("skills")) and ((.environment.skills | type) != "string" or (.environment.skills | test("\\A[a-z0-9][a-z0-9-]*\\z") | not))
      then "environment.skills must be a bundle name"

    elif [.environment | allstrings[] | select(cred)] | length > 0
      then "environment must carry no credential: anything with :// or @ in it, a private key, or a value shaped like an access key or token belongs in a vault"
    else "" end
  ' "$file" 2>/dev/null)"
  [[ -z "$invalid_environment" ]] || {
    llmctx_policy_error "$invalid_environment in $file"
    return 1
  }
}

# irreversiblePolicy: the SAME ladder, a different tenant. Governs commands
# that cannot be undone — force-push, history rewrite, branch deletion,
# recursive delete outside the repository.
#
# Its built-in default is `ask` for BOTH profiles, deliberately unlike
# branchPolicy. Branch protection is a strictness dial: a client engagement
# reasonably forbids what a personal repo merely reminds about. "Confirm
# before you destroy something" is not a dial — it is the same answer
# everywhere, and behavioural-guidelines §6 words it as "stop and confirm"
# rather than "never". Deriving it from the profile would have made the
# personal default `remind`, which for a destructive command means warning
# once and then allowing every one that follows.
#
# Resolved ON ITS OWN, not behind the file-level validation that
# llmctx_policy_resolve runs first. That validation returns 1 on a bad
# branchPolicy, and the hook that guards destructive commands fails open on a
# non-zero return — so one typo in an unrelated key (`branchPolicy: stirct`)
# switched this gate off (#77 review). This function validates only its own
# key; an unreadable file is treated as "nothing declared here" and resolution
# falls through to global config and the built-in, which is what makes the
# catastrophic-target rule apply anywhere. An explicit value still wins at
# every tier, so a repository that wants `deny` says so.
llmctx_policy_resolve_irreversible() {
  local root="$1" file value
  # Missing/null means unset; false and an empty string are explicit invalid
  # values. Use jq status so neither can fall through to a lower policy.
  file="$(llmctx_policy_file "$root")"
  if value="$(git -C "$root" config --local --get llmctx.irreversiblePolicy 2>/dev/null)"; then
    LLMCTX_IRREVERSIBLE_POLICY="$value"
    LLMCTX_IRREVERSIBLE_POLICY_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r 'if .irreversiblePolicy == null then error("unset") else .irreversiblePolicy end' "$file" 2>/dev/null)"; then
    LLMCTX_IRREVERSIBLE_POLICY="$value"
    LLMCTX_IRREVERSIBLE_POLICY_SOURCE="repo-policy"
  elif value="$(git config --global --includes --get llmctx.irreversiblePolicy 2>/dev/null)"; then
    LLMCTX_IRREVERSIBLE_POLICY="$value"
    LLMCTX_IRREVERSIBLE_POLICY_SOURCE="git-global"
  else
    LLMCTX_IRREVERSIBLE_POLICY="ask"
    LLMCTX_IRREVERSIBLE_POLICY_SOURCE="built-in"
  fi
  case "$LLMCTX_IRREVERSIBLE_POLICY" in
    off | remind | ask | deny) ;;
    *) llmctx_policy_error "invalid resolved irreversiblePolicy: \"$LLMCTX_IRREVERSIBLE_POLICY\"" || return 1 ;;
  esac
}

# outwardPolicy: the same ladder, a third tenant read by a hook. Governs
# actions that leave the machine -- `git push` and `gh` writes -- which no grant
# in the branch's git config covers (ADR-004, #89).
#
# Its built-in default is `ask` for both profiles, and it is resolved on its
# own, for the reasons given above for irreversiblePolicy. One thing differs,
# and it is the caller's: outward-gate.sh treats a failure here as `ask` on the
# commands it covers, where irreversible-gate.sh treats one as allow.
llmctx_policy_resolve_outward() {
  local root="$1" file value
  file="$(llmctx_policy_file "$root")"
  if value="$(git -C "$root" config --local --get llmctx.outwardPolicy 2>/dev/null)"; then
    LLMCTX_OUTWARD_POLICY="$value"
    LLMCTX_OUTWARD_POLICY_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r '.outwardPolicy // empty' "$file" 2>/dev/null)" && [[ -n "$value" ]]; then
    LLMCTX_OUTWARD_POLICY="$value"
    LLMCTX_OUTWARD_POLICY_SOURCE="repo-policy"
  elif value="$(git config --global --includes --get llmctx.outwardPolicy 2>/dev/null)"; then
    LLMCTX_OUTWARD_POLICY="$value"
    LLMCTX_OUTWARD_POLICY_SOURCE="git-global"
  else
    LLMCTX_OUTWARD_POLICY="ask"
    LLMCTX_OUTWARD_POLICY_SOURCE="built-in"
  fi
  case "$LLMCTX_OUTWARD_POLICY" in
    off | remind | ask | deny) ;;
    *) llmctx_policy_error "invalid resolved outwardPolicy: $LLMCTX_OUTWARD_POLICY" || return 1 ;;
  esac
}

# mergePolicy: what a session may do with a pull request it has finished.
# The same four tiers, a fourth tenant -- and the first one no hook reads: this
# is about what a session CHOOSES, not what it is stopped from doing, so the
# readers are skills (grab, start-a-session, the merge-queue pass).
#
#   hold              open it, record the review on it, say it is ready, stop.
#   review-and-merge  dispatch a FRESH reviewer, never the authoring context;
#                     merge only on a clean verdict, after CI, then clean up.
#   queue             someone else merges; say it is ready and move on.
#
# The built-in is `hold` for both profiles. A merge is the one step in the
# whole flow where a person in the loop costs least and protects most, so the
# cautious answer is the one a repository gets for saying nothing; the other
# two are a committed, reviewable decision rather than a sentence in a chat
# log. Resolved on its own, like irreversiblePolicy, so a typo in an
# unrelated key cannot decide it.
llmctx_policy_resolve_merge() {
  local root="$1" file value
  file="$(llmctx_policy_file "$root")"
  if value="$(git -C "$root" config --local --get llmctx.mergePolicy 2>/dev/null)"; then
    LLMCTX_MERGE_POLICY="$value"
    LLMCTX_MERGE_POLICY_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r '.mergePolicy // empty' "$file" 2>/dev/null)" && [[ -n "$value" ]]; then
    LLMCTX_MERGE_POLICY="$value"
    LLMCTX_MERGE_POLICY_SOURCE="repo-policy"
  elif value="$(git config --global --includes --get llmctx.mergePolicy 2>/dev/null)"; then
    LLMCTX_MERGE_POLICY="$value"
    LLMCTX_MERGE_POLICY_SOURCE="git-global"
  else
    LLMCTX_MERGE_POLICY="hold"
    LLMCTX_MERGE_POLICY_SOURCE="built-in"
  fi
  case "$LLMCTX_MERGE_POLICY" in
    hold | review-and-merge | queue) ;;
    *) llmctx_policy_error "invalid resolved mergePolicy: $LLMCTX_MERGE_POLICY" || return 1 ;;
  esac
}

# branchPolicy and protectedBranches, with the profile that sets the default:
# the branch rule, resolved ON ITS OWN like the three tenants above. The branch
# gate and the pre-commit backstop both fail open on a non-zero return, and
# they used to come through llmctx_policy_resolve, which validates every key
# first -- so `mergePolicy: review_and_merge`, or an environment block that did
# not validate, switched the branch rule off in a `client` repository (#323).
#
# One thing differs from those three, on purpose. They treat a file they cannot
# read as "nothing declared here" and carry on to the next tier. This one fails
# on its own keys, as the whole-file resolver always did. It returns 1 when the
# committed file does not parse, declares an unsupported schemaVersion, or
# holds a profile, branchPolicy or protectedBranches the validator rejects:
# the file is checked first, even for a key that repo-local Git config
# overrides. It also returns 1 when the value that wins comes from Git config
# and is invalid (for protectedBranches, empty or only spaces). A global Git
# config value that a higher tier overrides is not read. The branch gate and
# the backstop then allow; the Codex gate, `worktree.sh` and `agent-harness
# msg` take the list from llmctx_policy_protected_list below (#396, #484);
# `agent-delegate` refuses (#390); and `repo diff` reports the value. #323 kept
# that as it was and narrowed which keys can cause it.
llmctx_policy_resolve_branch() {
  local root="$1" file value profile_default
  llmctx_policy_validate_branch "$root" || return 1
  file="$(llmctx_policy_file "$root")"

  if value="$(git -C "$root" config --local --get llmctx.profile 2>/dev/null)"; then
    LLMCTX_PROFILE="$value"
    LLMCTX_PROFILE_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r '.profile // empty' "$file")" && [[ -n "$value" ]]; then
    LLMCTX_PROFILE="$value"
    LLMCTX_PROFILE_SOURCE="repo-policy"
  else
    LLMCTX_PROFILE="personal"
    LLMCTX_PROFILE_SOURCE="built-in"
  fi
  case "$LLMCTX_PROFILE" in
    personal | client) ;;
    *) llmctx_policy_error "invalid resolved profile: $LLMCTX_PROFILE" || return 1 ;;
  esac

  [[ "$LLMCTX_PROFILE" == "client" ]] && profile_default="deny" || profile_default="remind"
  if value="$(git -C "$root" config --local --get llmctx.branchPolicy 2>/dev/null)"; then
    LLMCTX_BRANCH_POLICY="$value"
    LLMCTX_BRANCH_POLICY_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r '.branchPolicy // empty' "$file")" && [[ -n "$value" ]]; then
    LLMCTX_BRANCH_POLICY="$value"
    LLMCTX_BRANCH_POLICY_SOURCE="repo-policy"
  elif value="$(git config --global --includes --get llmctx.branchPolicy 2>/dev/null)"; then
    LLMCTX_BRANCH_POLICY="$value"
    LLMCTX_BRANCH_POLICY_SOURCE="git-global"
  else
    LLMCTX_BRANCH_POLICY="$profile_default"
    LLMCTX_BRANCH_POLICY_SOURCE="built-in:$LLMCTX_PROFILE"
  fi
  case "$LLMCTX_BRANCH_POLICY" in
    off | remind | ask | deny) ;;
    *) llmctx_policy_error "invalid resolved branchPolicy: $LLMCTX_BRANCH_POLICY" || return 1 ;;
  esac

  if value="$(git -C "$root" config --local --get llmctx.protectedBranches 2>/dev/null)"; then
    LLMCTX_PROTECTED_BRANCHES="$value"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="git-local"
  elif [[ -f "$file" ]] && value="$(jq -r '.protectedBranches // [] | join(" ")' "$file")" && [[ -n "$value" ]]; then
    LLMCTX_PROTECTED_BRANCHES="$value"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="repo-policy"
  elif value="$(git config --global --includes --get llmctx.protectedBranches 2>/dev/null)"; then
    LLMCTX_PROTECTED_BRANCHES="$value"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="git-global"
  else
    LLMCTX_PROTECTED_BRANCHES="$LLMCTX_PROTECTED_DEFAULT"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="built-in"
  fi
  [[ -n "$LLMCTX_PROTECTED_BRANCHES" ]] ||
    llmctx_policy_error "resolved protectedBranches is empty" || return 1
  # A list of only spaces names no branch, so it fails as an empty one does
  # (#389); otherwise it would resolve and protect nothing.
  [[ -n "${LLMCTX_PROTECTED_BRANCHES//[[:space:]]/}" ]] ||
    llmctx_policy_error "resolved protectedBranches holds no branch name"
}

# The protected list for a caller that must have one even when the branch keys
# do not resolve: the Codex gate, which refuses a push to a protected branch
# whatever the policy says, `worktree.sh` and `agent-harness msg`. It returns 0
# when llmctx_policy_resolve_branch does. When that fails -- a typo in
# branchPolicy, a file that does not validate -- the list is still read, in the
# resolver's order: repo-local git config, the file, global git config, then
# the default. A value of only spaces names no branch and is passed over for
# the next source. The source says it was read directly and why, and the
# function returns 1 with LLMCTX_POLICY_ERROR kept for the caller to report
# (#396, #484). Call it where a non-zero return does not stop the script.
llmctx_policy_protected_list() {
  local root="$1" why file
  llmctx_policy_resolve_branch "$root" && return 0
  why="${LLMCTX_POLICY_ERROR:-the policy did not resolve}"
  file="$(llmctx_policy_file "$root")"
  if LLMCTX_PROTECTED_BRANCHES="$(git -C "$root" config --local --get llmctx.protectedBranches 2>/dev/null)" &&
    [[ -n "${LLMCTX_PROTECTED_BRANCHES//[[:space:]]/}" ]]; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="repo-local git config, read directly because $why"
  elif [[ -f "$file" ]] &&
    LLMCTX_PROTECTED_BRANCHES="$(jq -r '.protectedBranches // [] | join(" ")' "$file" 2>/dev/null)" &&
    [[ -n "${LLMCTX_PROTECTED_BRANCHES//[[:space:]]/}" ]]; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="$file, read directly because $why"
  elif LLMCTX_PROTECTED_BRANCHES="$(git config --global --includes --get llmctx.protectedBranches 2>/dev/null)" &&
    [[ -n "${LLMCTX_PROTECTED_BRANCHES//[[:space:]]/}" ]]; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="global git config, read directly because $why"
  else
    LLMCTX_PROTECTED_BRANCHES="$LLMCTX_PROTECTED_DEFAULT"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="built-in, because $why"
  fi
  return 1
}

# Whether <branch> is on the protected list the last resolve set, by exact
# name: the one membership test for every gate and tool (#484). The list is
# split on whitespace, as every reader split it before, and its entries are
# never matched against files: an entry holding `*`, `?` or `[` names itself.
llmctx_policy_is_protected() { # <branch>
  local b list=()
  read -r -d '' -a list <<<"${LLMCTX_PROTECTED_BRANCHES:-}" || true
  for b in ${list[@]+"${list[@]}"}; do
    [[ "$1" == "$b" ]] && return 0
  done
  return 1
}

# Whether a refspec's wildcard destination reaches a branch on that list (#484).
# git matches the pattern against full ref names, so `*` and `refs/heads/*`
# reach main while `feature/*` reaches nothing; the pattern is read the same way.
llmctx_policy_glob_protected() { # <wildcard destination, as written>
  local b list=()
  read -r -d '' -a list <<<"${LLMCTX_PROTECTED_BRANCHES:-}" || true
  for b in ${list[@]+"${list[@]}"}; do
    # shellcheck disable=SC2053 # the destination is matched as a pattern on purpose
    [[ "refs/heads/$b" == $1 ]] && return 0
  done
  return 1
}

# Every key, for the callers that report or inspect: `explain`, `repo diff`,
# and the outward gate's read of the protected list, which protects every
# branch when the whole file does not resolve. It validates the whole file first, so unlike the
# resolver above it fails on an invalid value in any key, bar the two it
# records below. The branch keys are checked again inside
# llmctx_policy_resolve_branch; that costs a few jq calls and keeps one way to
# read them.
llmctx_policy_resolve() {
  local root="$1"
  LLMCTX_POLICY_IRREVERSIBLE_LATER=1 LLMCTX_POLICY_OUTWARD_LATER=1 llmctx_policy_validate "$root" || return 1
  llmctx_policy_resolve_branch "$root" || return 1

  # Keep the invalid irreversible value for inspection, without failing the
  # callers of this composite resolver.
  LLMCTX_IRREVERSIBLE_POLICY_ERROR=""
  if ! llmctx_policy_resolve_irreversible "$root"; then
    case "$LLMCTX_POLICY_ERROR" in
      "invalid resolved irreversiblePolicy: "*)
        LLMCTX_IRREVERSIBLE_POLICY_ERROR="$LLMCTX_POLICY_ERROR"
        LLMCTX_POLICY_ERROR=""
        ;;
      *) return 1 ;;
    esac
  fi
  # An invalid outwardPolicy does not fail this function. It was first kept out
  # for branch-gate.sh and the pre-commit backstop, which fail OPEN and have
  # since moved to llmctx_policy_resolve_branch (#323). It stays out because
  # the outward gate is the one caller that fails the other way and asks on a
  # bad value, so nothing is lost by leaving the answer to it. The error is
  # kept beside the value for `llmctx explain` and `repo diff` to report.
  LLMCTX_OUTWARD_POLICY_ERROR=""
  if ! llmctx_policy_resolve_outward "$root"; then
    LLMCTX_OUTWARD_POLICY_ERROR="$LLMCTX_POLICY_ERROR"
    LLMCTX_POLICY_ERROR=""
  fi
  llmctx_policy_resolve_merge "$root" || return 1
}

# off 0, remind 1, ask 2, deny 3; for irreversiblePolicy remind counts as ask.
# An unknown word ranks 0, which can hide a lowering but never invent one. The
# effective value is validated by its resolver before it is ranked. The branch
# baseline is validated by llmctx_policy_validate_branch. The irreversible
# baseline is not, so llmctx_policy_lowered_guards reads an off-ladder committed
# value as ask, as irreversible-gate.sh does, before it ranks it.
llmctx_policy_rank() {
  case "$1" in
    off) echo 0 ;;
    remind) if [[ "${2:-}" == irreversible ]]; then echo 2; else echo 1; fi ;;
    ask) echo 2 ;;
    deny) echo 3 ;;
    *) echo 0 ;;
  esac
}

# Which guards a session's own Git config has lowered (#401). Reports only: it
# never fails a caller, and prints nothing when nothing is lowered.
#
# A guard is lowered when the value in effect ranks below the value the
# committed file and the profile default would give with no repo-local or
# global Git config at all, on off < remind < ask < deny. The comparison is on
# the value, not the tier: a repo-local `profile` that swaps a client deny
# default for a personal remind one is a lowering too, and a value that only
# restates or raises the baseline is not.
#
# Prints one tab-separated row per lowered guard:
#   <guard> <baseline> <effective> <source of the effective value>
# A branchPolicy that does not resolve is skipped, never reported. An
# irreversiblePolicy whose resolved value is off the ladder is compared as ask,
# as its gate reads it, and shown as written; any other failure is skipped.
llmctx_policy_lowered_guards() (
  local root="$1" file baseline_profile baseline value source variable effective shown
  # A session starts anywhere in a repository, or outside one; a hook's
  # inherited Git directory must not select another repository's policy.
  while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
  root="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || return 0
  file="$(llmctx_policy_file "$root")"

  if llmctx_policy_resolve_branch "$root" 2>/dev/null; then
    baseline_profile=personal
    if [[ -f "$file" ]] && value="$(jq -r '.profile // empty' "$file" 2>/dev/null)" && [[ -n "$value" ]]; then
      baseline_profile="$value"
    fi
    if [[ "$baseline_profile" == "client" ]]; then baseline="deny"; else baseline="remind"; fi
    if [[ -f "$file" ]] && value="$(jq -r '.branchPolicy // empty' "$file" 2>/dev/null)" && [[ -n "$value" ]]; then
      baseline="$value"
    fi
    source="$LLMCTX_BRANCH_POLICY_SOURCE"
    if [[ "$source" == built-in:* && "$LLMCTX_PROFILE_SOURCE" == git-local ]]; then source="git-local profile"; fi
    if [[ "$(llmctx_policy_rank "$baseline" branch)" -gt "$(llmctx_policy_rank "$LLMCTX_BRANCH_POLICY" branch)" ]]; then
      printf 'branchPolicy\t%s\t%s\t%s\n' "$baseline" "$LLMCTX_BRANCH_POLICY" "$source"
    fi
  fi

  # irreversible-gate.sh reads a resolved value that is off the ladder as ask,
  # so that is the value in effect, shown as written. The file that does not
  # parse, or any other failure, leaves nothing to compare and is skipped.
  effective="" shown=""
  if llmctx_policy_resolve_irreversible "$root" 2>/dev/null; then
    effective="$LLMCTX_IRREVERSIBLE_POLICY" shown="$effective"
  else
    case "$LLMCTX_POLICY_ERROR" in
      "invalid resolved irreversiblePolicy: "*)
        effective="ask" shown="$LLMCTX_IRREVERSIBLE_POLICY (read as ask)"
        ;;
    esac
  fi
  if [[ -n "$effective" ]]; then
    baseline="ask"
    if [[ -f "$file" ]] && value="$(jq -r 'if .irreversiblePolicy == null then error("unset") else .irreversiblePolicy end' "$file" 2>/dev/null)"; then
      baseline="$value"
    fi
    case "$baseline" in off | remind | ask | deny) ;; *) baseline="ask" ;; esac
    if [[ "$(llmctx_policy_rank "$baseline" irreversible)" -gt "$(llmctx_policy_rank "$effective" irreversible)" ]]; then
      printf 'irreversiblePolicy\t%s\t%s\t%s\n' "$baseline" "$shown" "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE"
    fi
  fi
  return 0
)

# The same rows as one line for a session-start notice; empty when none.
llmctx_policy_lowered_message() {
  local rows guard from to source out="" sep=""
  rows="$(llmctx_policy_lowered_guards "$1")"
  [[ -n "$rows" ]] || return 0
  while IFS=$'\t' read -r guard from to source; do
    out="${out}${sep}${guard} is ${to}, down from ${from} (${source})"
    sep="; "
  done <<<"$rows"
  printf 'Guard lowered by Git config: %s.\n' "$out"
}
