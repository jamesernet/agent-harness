#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../bin/lib/policy.sh
source "$SRC/bin/lib/policy.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-policy-test.XXXXXX")"
repo="$tmp/repo"
global_config="$tmp/global.gitconfig"
mkdir -p "$repo"
git -C "$repo" init -q
export GIT_CONFIG_GLOBAL="$global_config"

fail() {
  echo "policy test failed: $*" >&2
  exit 1
}

assert_eq() {
  [[ "$1" == "$2" ]] || fail "expected '$2', got '$1'"
}

llmctx_policy_resolve "$repo"
assert_eq "$LLMCTX_PROFILE" personal
assert_eq "$LLMCTX_BRANCH_POLICY" remind
assert_eq "$LLMCTX_PROTECTED_BRANCHES" "main master"
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" ask
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE" "built-in"

printf '%s\n' '{"schemaVersion":1,"profile":"client","protectedBranches":["main","stage"]}' >"$repo/.llmctx.json"
llmctx_policy_resolve "$repo"
assert_eq "$LLMCTX_PROFILE" client
assert_eq "$LLMCTX_PROFILE_SOURCE" repo-policy
assert_eq "$LLMCTX_BRANCH_POLICY" deny
assert_eq "$LLMCTX_BRANCH_POLICY_SOURCE" built-in:client
assert_eq "$LLMCTX_PROTECTED_BRANCHES" "main stage"

git config --global llmctx.branchPolicy ask
llmctx_policy_resolve "$repo"
assert_eq "$LLMCTX_BRANCH_POLICY" ask
assert_eq "$LLMCTX_BRANCH_POLICY_SOURCE" git-global

git -C "$repo" config --local llmctx.profile personal
git -C "$repo" config --local llmctx.branchPolicy off
git -C "$repo" config --local llmctx.protectedBranches "trunk release"
llmctx_policy_resolve "$repo"
assert_eq "$LLMCTX_PROFILE" personal
assert_eq "$LLMCTX_PROFILE_SOURCE" git-local
assert_eq "$LLMCTX_BRANCH_POLICY" off
assert_eq "$LLMCTX_BRANCH_POLICY_SOURCE" git-local
assert_eq "$LLMCTX_PROTECTED_BRANCHES" "trunk release"

printf '%s\n' '{"schemaVersion":99,"profile":"client"}' >"$repo/.llmctx.json"
if llmctx_policy_resolve "$repo"; then
  fail "unsupported schemaVersion was accepted"
fi
[[ "$LLMCTX_POLICY_ERROR" == *"unsupported schemaVersion"* ]] ||
  fail "unexpected validation error: $LLMCTX_POLICY_ERROR"

# environment: names only, never a value or a vault reference. The validator is
# the gate that keeps a client identity map out of a repo the client can read.
printf '%s\n' '{"schemaVersion":1,"environment":{"target":"cloudflare-pages","cloud":{"cloudflareAccount":"abc"},"secrets":["CLOUDFLARE_API_TOKEN"]}}' >"$repo/.llmctx.json"
llmctx_policy_validate "$repo" || fail "a names-only environment should validate: $LLMCTX_POLICY_ERROR"

printf '%s\n' '{"schemaVersion":1,"environment":{"target":"cloudflare-pages","secrets":["op://Vault/Item/field"]}}' >"$repo/.llmctx.json"
llmctx_policy_validate "$repo" && fail "a vault reference in secrets must be rejected"

printf '%s\n' '{"schemaVersion":1,"environment":{"target":"Not A Slug"}}' >"$repo/.llmctx.json"
llmctx_policy_validate "$repo" && fail "a non-slug target must be rejected"

printf '%s\n' '{"schemaVersion":1,"environment":{"cloud":{"awsProfile":"x"}}}' >"$repo/.llmctx.json"
llmctx_policy_validate "$repo" && fail "an environment without a target must be rejected"

# A name ending in a newline is not a plain name. In jq's regex engine `$`
# also matches before one final "\n", so a check anchored with ^...$ let it
# through. Each field must reject it with its usual message, and still accept
# the same value without it. The JSON text carries the escape \n, and the guard
# below proves it decodes to a real newline rather than a backslash and an n.
environment_rejects_trailing_newline() { # label plain-environment newline-environment message
  local label="$1" plain="$2" newline="$3" message="$4"
  printf '{"schemaVersion":1,"environment":%s}\n' "$plain" >"$repo/.llmctx.json"
  llmctx_policy_validate "$repo" || fail "$label without a trailing newline should validate: $LLMCTX_POLICY_ERROR"
  printf '{"schemaVersion":1,"environment":%s}\n' "$newline" >"$repo/.llmctx.json"
  jq -e '[.environment | .. | strings | select(endswith("\n"))] | length == 1' "$repo/.llmctx.json" >/dev/null ||
    fail "$label fixture does not hold a value ending in a newline"
  if llmctx_policy_validate "$repo"; then
    fail "$label ending in a newline must be rejected"
  fi
  [[ "$LLMCTX_POLICY_ERROR" == *"$message"* ]] ||
    fail "$label: unexpected validation error: $LLMCTX_POLICY_ERROR"
}

environment_rejects_trailing_newline "environment.target" \
  '{"target":"cloudflare-pages"}' \
  '{"target":"cloudflare-pages\n"}' \
  "environment.target must be a lowercase slug"

environment_rejects_trailing_newline "environment.cloud value" \
  '{"target":"other","cloud":{"awsProfile":"acme"}}' \
  '{"target":"other","cloud":{"awsProfile":"acme\n"}}' \
  "environment.cloud values must be plain identifiers"

environment_rejects_trailing_newline "environment.secrets entry" \
  '{"target":"other","secrets":["FOO"]}' \
  '{"target":"other","secrets":["FOO\n"]}' \
  "environment.secrets must be environment variable NAMES, not values"

environment_rejects_trailing_newline "environment.tools entry" \
  '{"target":"other","tools":["wrangler"]}' \
  '{"target":"other","tools":["wrangler\n"]}' \
  "environment.tools and .mcp must be plain names"

environment_rejects_trailing_newline "environment.mcp entry" \
  '{"target":"other","mcp":["cloudflare"]}' \
  '{"target":"other","mcp":["cloudflare\n"]}' \
  "environment.tools and .mcp must be plain names"

environment_rejects_trailing_newline "environment.skills" \
  '{"target":"other","skills":"website"}' \
  '{"target":"other","skills":"website\n"}' \
  "environment.skills must be a bundle name"

# A key under environment.cloud is printed back by `agent-harness env explain` beside
# its value, so it is held to a name too. The credential denylist cannot see it:
# [.. | strings] yields no object keys. The guard compares the decoded keys, so
# a "\n" in the fixture is proven to be a real newline.
environment_cloud_key_rejected() { # label cloud-object decoded-keys
  local label="$1" cloud="$2" keys="$3"
  printf '{"schemaVersion":1,"environment":{"target":"other","cloud":%s}}\n' "$cloud" >"$repo/.llmctx.json"
  [[ "$(jq -c '.environment.cloud | keys' "$repo/.llmctx.json")" == "$keys" ]] ||
    fail "$label fixture does not decode to the keys $keys"
  if llmctx_policy_validate "$repo"; then
    fail "$label must be rejected"
  fi
  [[ "$LLMCTX_POLICY_ERROR" == *"environment.cloud keys must be plain identifiers"* ]] ||
    fail "$label: unexpected validation error: $LLMCTX_POLICY_ERROR"
}

printf '%s\n' '{"schemaVersion":1,"environment":{"target":"other","cloud":{"awsProfile":"acme-readonly","awsRegion":"us-west-2"}}}' >"$repo/.llmctx.json"
llmctx_policy_validate "$repo" || fail "awsProfile and awsRegion keys should validate: $LLMCTX_POLICY_ERROR"

# A value shaped like a token is turned away by the credential denylist, and
# the message says what it matches. It has no host test, so it names none (#843).
printf '%s\n' '{"schemaVersion":1,"environment":{"target":"other","cloud":{"awsRegion":"ghp_abcdef"}}}' >"$repo/.llmctx.json"
if llmctx_policy_validate "$repo"; then
  fail "a token-shaped environment value must be rejected"
fi
[[ "$LLMCTX_POLICY_ERROR" == "environment must carry no credential: anything with :// or @ in it, a private key, or a value shaped like an access key or token belongs in a vault in "* ]] ||
  fail "the credential refusal does not say what it matches: $LLMCTX_POLICY_ERROR"

# An access key id is letters and digits, so it fits the identifier shape; only
# the credential denylist can turn it away.
environment_cloud_key_rejected "an environment.cloud key shaped like an access key id" \
  '{"AKIAIOSFODNN7EXAMPLE":"acme"}' \
  '["AKIAIOSFODNN7EXAMPLE"]'

environment_cloud_key_rejected "an environment.cloud key with a newline inside it" \
  '{"aws\nProfile":"acme"}' \
  '["aws\nProfile"]'

environment_cloud_key_rejected "an environment.cloud key ending in a newline" \
  '{"awsProfile\n":"acme"}' \
  '["awsProfile\n"]'

environment_cloud_key_rejected "an environment.cloud key with a scheme" \
  '{"vault://op/item":"acme"}' \
  '["vault://op/item"]'

# The key shape is camelCase letters and digits, stricter than a value: a dash or
# a leading digit is a value's shape, not a key's.
environment_cloud_key_rejected "an environment.cloud key with a dash" \
  '{"aws-profile":"acme"}' \
  '["aws-profile"]'

environment_cloud_key_rejected "an environment.cloud key with a leading digit" \
  '{"1abc":"acme"}' \
  '["1abc"]'

# agent-harness env check relies on this: it reports an unmapped requires_env name as
# a conflict rather than hinting it, because an UPPER_SNAKE key is rejected.
environment_cloud_key_rejected "an environment.cloud key in UPPER_SNAKE" \
  '{"AWS_PROFILE":"acme"}' \
  '["AWS_PROFILE"]'

environment_cloud_key_rejected "an environment.cloud key with a dot" \
  '{"aws.profile":"acme"}' \
  '["aws.profile"]'

rm -f "$repo/.llmctx.json"

# --- mergePolicy: the same four tiers, read by skills rather than hooks ------
#
# What a session may do with a pull request it has finished. The default is
# `hold` for both profiles: a merge is where a person in the loop costs least,
# so the cautious answer is what saying nothing gets you. Validated by value,
# unlike briefs/claudeImport, because a misspelling should be heard from
# `repo diff` rather than silently ignored by the skill meant to obey it.

mrepo="$tmp/mergerepo"
mkdir -p "$mrepo"
git -C "$mrepo" init -q

llmctx_policy_resolve "$mrepo" || fail "resolve failed with nothing declared: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == hold ]] || fail "built-in mergePolicy was $LLMCTX_MERGE_POLICY, expected hold"
[[ "$LLMCTX_MERGE_POLICY_SOURCE" == built-in ]] || fail "built-in source was $LLMCTX_MERGE_POLICY_SOURCE"

# ...for a client profile too: unlike branchPolicy, this is not a strictness dial.
printf '%s\n' '{"schemaVersion":1,"profile":"client"}' >"$mrepo/.llmctx.json"
llmctx_policy_resolve "$mrepo" || fail "resolve failed for a client profile: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == hold ]] || fail "client default mergePolicy was $LLMCTX_MERGE_POLICY, expected hold"

for v in hold review-and-merge queue; do
  printf '{"schemaVersion":1,"mergePolicy":"%s"}\n' "$v" >"$mrepo/.llmctx.json"
  llmctx_policy_resolve "$mrepo" || fail "resolve failed for mergePolicy $v: $LLMCTX_POLICY_ERROR"
  [[ "$LLMCTX_MERGE_POLICY" == "$v" ]] || fail "committed mergePolicy $v resolved as $LLMCTX_MERGE_POLICY"
  [[ "$LLMCTX_MERGE_POLICY_SOURCE" == repo-policy ]] || fail "committed source was $LLMCTX_MERGE_POLICY_SOURCE"
done

# An invalid value is LOUD, at validation, before anything resolves.
printf '%s\n' '{"schemaVersion":1,"mergePolicy":"merge-it-and-hope"}' >"$mrepo/.llmctx.json"
if llmctx_policy_resolve "$mrepo" 2>/dev/null; then
  fail "an invalid mergePolicy resolved instead of erroring"
fi
[[ "$LLMCTX_POLICY_ERROR" == *"invalid mergePolicy"* ]] ||
  fail "the error did not name the key: $LLMCTX_POLICY_ERROR"

# Tier order: repo-local git config outranks the committed file, which
# outranks global config.
printf '%s\n' '{"schemaVersion":1,"mergePolicy":"queue"}' >"$mrepo/.llmctx.json"
git config --global llmctx.mergePolicy review-and-merge
llmctx_policy_resolve "$mrepo" || fail "resolve failed with a global set: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == queue ]] || fail "the committed file did not outrank global config"
rm -f "$mrepo/.llmctx.json"
llmctx_policy_resolve "$mrepo" || fail "resolve failed with only a global set: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == review-and-merge && "$LLMCTX_MERGE_POLICY_SOURCE" == git-global ]] ||
  fail "global mergePolicy was $LLMCTX_MERGE_POLICY (source $LLMCTX_MERGE_POLICY_SOURCE)"
git -C "$mrepo" config --local llmctx.mergePolicy hold
llmctx_policy_resolve "$mrepo" || fail "resolve failed with a local set: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == hold && "$LLMCTX_MERGE_POLICY_SOURCE" == git-local ]] ||
  fail "repo-local mergePolicy did not win: $LLMCTX_MERGE_POLICY ($LLMCTX_MERGE_POLICY_SOURCE)"
git -C "$mrepo" config --local --unset llmctx.mergePolicy
git config --global --unset llmctx.mergePolicy

# A typo in an unrelated key must not decide this one: resolved on its own,
# the way irreversiblePolicy is.
printf '%s\n' '{"schemaVersion":1,"branchPolicy":"stirct","mergePolicy":"queue"}' >"$mrepo/.llmctx.json"
llmctx_policy_resolve_merge "$mrepo" || fail "resolve_merge failed behind a bad branchPolicy: $LLMCTX_POLICY_ERROR"
[[ "$LLMCTX_MERGE_POLICY" == queue ]] || fail "a typo in branchPolicy changed mergePolicy to $LLMCTX_MERGE_POLICY"
rm -f "$mrepo/.llmctx.json"

# --- irreversiblePolicy: the same four tiers, a different default -----------
#
# In its OWN repository. Earlier cases in this file leave local and global
# overrides behind on purpose, and asserting a default against that state would
# be asserting against test order rather than against the resolver.
irepo="$tmp/irrev"
mkdir -p "$irepo"
git -C "$irepo" init -q
# Its own global config as well as its own repository: this block asserts what
# the resolver does, which means nothing an earlier case set may still be
# visible at any tier.
GIT_CONFIG_GLOBAL="$tmp/irrev.gitconfig"
: >"$GIT_CONFIG_GLOBAL"

# The built-in is `ask` for BOTH profiles, deliberately unlike branchPolicy —
# which the same resolve call shows deriving `deny` from the client profile.
printf '%s\n' '{"schemaVersion":1,"profile":"client"}' >"$irepo/.llmctx.json"
llmctx_policy_resolve "$irepo"
assert_eq "$LLMCTX_BRANCH_POLICY" deny
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" ask
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE" "built-in"

printf '%s\n' '{"schemaVersion":1,"profile":"personal"}' >"$irepo/.llmctx.json"
llmctx_policy_resolve "$irepo"
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" ask

# global < repo-policy < git-local
git config --global llmctx.irreversiblePolicy off
llmctx_policy_resolve "$irepo"
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" off
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE" "git-global"

printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"deny"}' >"$irepo/.llmctx.json"
llmctx_policy_resolve "$irepo"
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" deny
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE" "repo-policy"

git -C "$irepo" config --local llmctx.irreversiblePolicy ask
llmctx_policy_resolve "$irepo"
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY" ask
assert_eq "$LLMCTX_IRREVERSIBLE_POLICY_SOURCE" "git-local"
git -C "$irepo" config --local --unset llmctx.irreversiblePolicy
git config --global --unset llmctx.irreversiblePolicy

# Validation reports an invalid irreversible value; unrelated branch guards
# must still resolve and enforce their own policy.
printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"sometimes"}' >"$irepo/.llmctx.json"
if llmctx_policy_validate "$irepo"; then
  fail "an invalid irreversiblePolicy was accepted"
fi
[[ "$LLMCTX_POLICY_ERROR" == *irreversiblePolicy* ]] ||
  fail "the error does not name the field: $LLMCTX_POLICY_ERROR"

# A bad irreversible key must not disable protected edits or the commit
# backstop. Inspection must retain the error that enforcement skips (#255).
git -C "$irepo" symbolic-ref HEAD refs/heads/main
for encoded in false '""' '"sometimes"'; do
  printf '{"schemaVersion":1,"profile":"client","irreversiblePolicy":%s}\n' "$encoded" >"$irepo/.llmctx.json"
  edit="$(jq -nc --arg r "$irepo" --arg f "$irepo/note.md" \
    '{tool_name:"Edit",cwd:$r,tool_input:{file_path:$f}}')"
  result="$(printf '%s' "$edit" | "$BASH" "$SRC/bin/claude-hooks/branch-gate.sh")"
  [[ "$result" == *'"permissionDecision": "deny"'* ]] ||
    fail "committed $encoded irreversiblePolicy disabled protected edits"
  status=0
  result="$(cd "$irepo" && "$BASH" "$SRC/bin/git-hooks/pre-commit" 2>&1)" || status=$?
  [[ "$status" == 1 && "$result" == *'blocked: on protected branch "main"'* ]] ||
    fail "committed $encoded irreversiblePolicy disabled the commit backstop: $result"
  llmctx_policy_resolve "$irepo" || fail "invalid irreversible key disabled branch resolution"
  assert_eq "$LLMCTX_BRANCH_POLICY" deny
  [[ "$LLMCTX_IRREVERSIBLE_POLICY_ERROR" == *irreversiblePolicy* ]] ||
    fail "composite resolution lost the irreversible error"
  status=0
  result="$("$BASH" "$SRC/bin/explain.sh" irreversiblePolicy "$irepo" 2>&1)" || status=$?
  [[ "$status" == 1 && "$result" == *irreversiblePolicy* ]] ||
    fail "inspection accepted invalid irreversiblePolicy $encoded"
  status=0
  result="$("$BASH" "$SRC/bin/repo-diff.sh" --json "$irepo")" || status=$?
  [[ "$status" == 1 ]] || fail "repo diff accepted invalid irreversiblePolicy $encoded"
  jq -e '.findings[] | select(.id == "irreversible-policy" and .status == "CONFLICT")' \
    <<<"$result" >/dev/null || fail "repo diff lost the irreversible configuration finding"
done
printf '%s\n' '{"schemaVersion":1,"profile":"client","irreversiblePolicy":"ask"}' >"$irepo/.llmctx.json"
llmctx_policy_resolve "$irepo"
[[ -z "$LLMCTX_IRREVERSIBLE_POLICY_ERROR" ]] || fail "irreversible error outlived the bad value"

# --- outwardPolicy: the same tiers again, for push and gh writes ------------
#
# In its own repository and its own global config, for the reason the
# irreversiblePolicy block gives.
orepo="$tmp/outward"
mkdir -p "$orepo"
git -C "$orepo" init -q
GIT_CONFIG_GLOBAL="$tmp/outward.gitconfig"
: >"$GIT_CONFIG_GLOBAL"

# The built-in is `ask` for both profiles, like irreversiblePolicy.
for prof in personal client; do
  printf '{"schemaVersion":1,"profile":"%s"}\n' "$prof" >"$orepo/.llmctx.json"
  llmctx_policy_resolve "$orepo" || fail "resolve failed for profile $prof: $LLMCTX_POLICY_ERROR"
  assert_eq "$LLMCTX_OUTWARD_POLICY" ask
  assert_eq "$LLMCTX_OUTWARD_POLICY_SOURCE" "built-in"
done
rm -f "$orepo/.llmctx.json"

# global < repo-policy < git-local
git config --global llmctx.outwardPolicy off
llmctx_policy_resolve_outward "$orepo"
assert_eq "$LLMCTX_OUTWARD_POLICY" off
assert_eq "$LLMCTX_OUTWARD_POLICY_SOURCE" "git-global"

printf '%s\n' '{"schemaVersion":1,"outwardPolicy":"deny"}' >"$orepo/.llmctx.json"
llmctx_policy_resolve_outward "$orepo"
assert_eq "$LLMCTX_OUTWARD_POLICY" deny
assert_eq "$LLMCTX_OUTWARD_POLICY_SOURCE" "repo-policy"

git -C "$orepo" config --local llmctx.outwardPolicy remind
llmctx_policy_resolve_outward "$orepo"
assert_eq "$LLMCTX_OUTWARD_POLICY" remind
assert_eq "$LLMCTX_OUTWARD_POLICY_SOURCE" "git-local"
git -C "$orepo" config --local --unset llmctx.outwardPolicy
git config --global --unset llmctx.outwardPolicy

# The whole-file resolve carries it too, so `agent-harness explain` can report it.
llmctx_policy_resolve "$orepo" || fail "resolve failed with outwardPolicy committed: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_OUTWARD_POLICY" deny

# An invalid value is rejected at validation and names its key...
printf '%s\n' '{"schemaVersion":1,"outwardPolicy":"sometimes"}' >"$orepo/.llmctx.json"
if llmctx_policy_validate "$orepo"; then
  fail "an invalid outwardPolicy was accepted"
fi
[[ "$LLMCTX_POLICY_ERROR" == *"invalid outwardPolicy"* ]] ||
  fail "the error does not name the field: $LLMCTX_POLICY_ERROR"
# ...and the resolver on its own refuses it instead of handing it to a gate.
if llmctx_policy_resolve_outward "$orepo"; then
  fail "an invalid outwardPolicy resolved"
fi
rm -f "$orepo/.llmctx.json"
git -C "$orepo" config --local llmctx.outwardPolicy sometimes
if llmctx_policy_resolve_outward "$orepo"; then
  fail "an invalid repo-local outwardPolicy resolved"
fi
git -C "$orepo" config --local --unset llmctx.outwardPolicy

# A typo in an unrelated key must not decide this one: resolved on its own.
printf '%s\n' '{"schemaVersion":1,"branchPolicy":"stirct","outwardPolicy":"deny"}' >"$orepo/.llmctx.json"
llmctx_policy_resolve_outward "$orepo" || fail "resolve_outward failed behind a bad branchPolicy: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_OUTWARD_POLICY" deny
rm -f "$orepo/.llmctx.json"

GIT_CONFIG_GLOBAL="$global_config"

# An invalid outwardPolicy is the outward gate's to answer for, and it asks.
# It must not fail the whole resolve: the branch gate and the pre-commit
# backstop both fail open on that, so one bad value for this key used to switch
# the branch rule off (#89 review). The resolve records the error and carries on.
git -C "$orepo" config --local llmctx.branchPolicy deny
git -C "$orepo" config --local llmctx.outwardPolicy sometimes
llmctx_policy_resolve "$orepo" || fail "an invalid repo-local outwardPolicy failed the whole resolve: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_BRANCH_POLICY" deny
[[ "$LLMCTX_OUTWARD_POLICY_ERROR" == *outwardPolicy* ]] || fail "the resolve did not record the invalid outwardPolicy"
git -C "$orepo" config --local --unset llmctx.outwardPolicy

git config --global llmctx.outwardPolicy sometimes
llmctx_policy_resolve "$orepo" || fail "an invalid global outwardPolicy failed the whole resolve: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_BRANCH_POLICY" deny
git config --global --unset llmctx.outwardPolicy

printf '%s\n' '{"schemaVersion":1,"outwardPolicy":"sometimes"}' >"$orepo/.llmctx.json"
llmctx_policy_resolve "$orepo" || fail "an invalid committed outwardPolicy failed the whole resolve: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_BRANCH_POLICY" deny
[[ "$LLMCTX_OUTWARD_POLICY_ERROR" == *outwardPolicy* ]] || fail "the resolve did not record the invalid committed outwardPolicy"
# ...while validation on its own, which is what `env check` runs, still says so.
if llmctx_policy_validate "$orepo"; then
  fail "validation accepted an invalid committed outwardPolicy"
fi
rm -f "$orepo/.llmctx.json"

llmctx_policy_resolve "$orepo" || fail "resolve failed once the value was gone: $LLMCTX_POLICY_ERROR"
[[ -z "$LLMCTX_OUTWARD_POLICY_ERROR" ]] || fail "the recorded error outlived the bad value: $LLMCTX_OUTWARD_POLICY_ERROR"
assert_eq "$LLMCTX_OUTWARD_POLICY" ask
git -C "$orepo" config --local --unset llmctx.branchPolicy

# A protected list of only spaces names no branch, and resolves the way an
# empty one does: the branch rule reports it instead of protecting nothing in
# silence (#389). A list with a real name beside a blank one still resolves.
wrepo="$tmp/whitespace"
git init -q -b main "$wrepo"
git -C "$wrepo" config --local llmctx.protectedBranches " "
if llmctx_policy_resolve_branch "$wrepo"; then
  fail "a git-local protectedBranches of only spaces resolved to '$LLMCTX_PROTECTED_BRANCHES'"
fi
[[ "$LLMCTX_POLICY_ERROR" == *"protectedBranches holds no branch name"* ]] ||
  fail "the whitespace-only error is not the no-name one: $LLMCTX_POLICY_ERROR"
git -C "$wrepo" config --local --unset llmctx.protectedBranches
git config --global llmctx.protectedBranches "$(printf ' \t ')"
if llmctx_policy_resolve_branch "$wrepo"; then
  fail "a global protectedBranches of only spaces resolved to '$LLMCTX_PROTECTED_BRANCHES'"
fi
[[ "$LLMCTX_POLICY_ERROR" == *"holds no branch name"* ]] ||
  fail "the global whitespace-only error is not the no-name one: $LLMCTX_POLICY_ERROR"
git config --global --unset llmctx.protectedBranches
printf '%s\n' '{"schemaVersion":1,"protectedBranches":[" "]}' >"$wrepo/.llmctx.json"
if llmctx_policy_resolve_branch "$wrepo"; then
  fail "a committed protectedBranches of only spaces resolved to '$LLMCTX_PROTECTED_BRANCHES'"
fi
status=0
result="$(cd "$wrepo" && "$BASH" "$SRC/bin/git-hooks/pre-commit" 2>&1)" || status=$?
[[ "$status" == 0 && "$result" == *'branch check skipped'*protectedBranches* ]] ||
  fail "the backstop did not warn about a protected list of only spaces: $result"
printf '%s\n' '{"schemaVersion":1,"protectedBranches":["main"," "]}' >"$wrepo/.llmctx.json"
llmctx_policy_resolve_branch "$wrepo" || fail "a list naming main beside a blank entry did not resolve: $LLMCTX_POLICY_ERROR"
[[ " $LLMCTX_PROTECTED_BRANCHES " == *" main "* ]] || fail "main fell out of the list: '$LLMCTX_PROTECTED_BRANCHES'"

# The repo-local tier is .git/config alone (#399): a value pulled in through
# include.path, or set in a worktree's config.worktree, is not read. A session
# can edit an included file freely, so reading it would get round the outward
# gate's prompt on git config writes to outwardPolicy and protectedBranches, and
# to branchPolicy and irreversiblePolicy when the write lowers them (#401).
irepo2="$tmp/includes"
git init -q -b main "$irepo2"
none_local() { # <where>: no key the resolvers read came from repo-local config
  llmctx_policy_resolve_branch "$irepo2" || fail "$1 broke branch resolution: $LLMCTX_POLICY_ERROR"
  assert_eq "$LLMCTX_PROTECTED_BRANCHES" "main master"
  llmctx_policy_resolve_irreversible "$irepo2" || fail "$1 broke irreversible resolution: $LLMCTX_POLICY_ERROR"
  llmctx_policy_resolve_outward "$irepo2" || fail "$1 broke outward resolution: $LLMCTX_POLICY_ERROR"
  llmctx_policy_resolve_merge "$irepo2" || fail "$1 broke merge resolution: $LLMCTX_POLICY_ERROR"
  local key source
  for key in PROFILE BRANCH_POLICY IRREVERSIBLE_POLICY OUTWARD_POLICY MERGE_POLICY; do
    source="LLMCTX_${key}_SOURCE"
    [[ "${!source}" != git-local ]] || fail "$1: repo-local ${key} outside .git/config was read"
  done
}
for k in protectedBranches=release branchPolicy=off profile=client irreversiblePolicy=off outwardPolicy=off mergePolicy=queue; do
  printf '[llmctx]\n\t%s = %s\n' "${k%%=*}" "${k#*=}"
done >"$tmp/included.gitconfig"
git -C "$irepo2" config --local include.path "$tmp/included.gitconfig"
none_local "an include in .git/config"
git -C "$irepo2" config --local --unset include.path
git -C "$irepo2" config --local extensions.worktreeConfig true
for k in protectedBranches=release branchPolicy=off profile=client irreversiblePolicy=off outwardPolicy=off mergePolicy=queue; do
  git -C "$irepo2" config --worktree "llmctx.${k%%=*}" "${k#*=}"
done
none_local "config.worktree"

# One membership test for every gate and tool (#484): an exact name on the list
# the last resolve set, split on any whitespace.
LLMCTX_PROTECTED_BRANCHES="$(printf 'main\trelease\nstage')"
for b in main release stage; do
  llmctx_policy_is_protected "$b" || fail "$b is on the list but did not count as protected"
done
for b in mai heads/main refs/heads/main "main release" ""; do
  if llmctx_policy_is_protected "$b"; then
    fail "'$b' counted as protected against '$LLMCTX_PROTECTED_BRANCHES'"
  fi
done
unset LLMCTX_PROTECTED_BRANCHES
if llmctx_policy_is_protected main; then
  fail "main counted as protected with no list resolved"
fi

# A wildcard destination reaches a protected branch when the branch's full ref
# matches it, as git matches it (#484): `*` and `refs/heads/*` reach main,
# `refs/heads/feature/*`, `feature/*` and `refs/tags/*` do not.
LLMCTX_PROTECTED_BRANCHES="$(printf 'main\trelease/1')"
for p in '*' 'refs/heads/*' 'refs/*' 'refs/heads/ma*' 'refs/heads/release/*'; do
  llmctx_policy_glob_protected "$p" || fail "'$p' did not count as reaching a protected branch"
done
for p in 'refs/heads/feature/*' 'feature/*' 'refs/tags/*' 'heads/*' 'main*'; do
  if llmctx_policy_glob_protected "$p"; then
    fail "'$p' counted as reaching a protected branch of '$LLMCTX_PROTECTED_BRANCHES'"
  fi
done
# The list is split as written, never matched against files: an entry holding
# `?` names itself, even in a directory where a file matches it.
mkdir -p "$tmp/globdir"
: >"$tmp/globdir/mainx"
LLMCTX_PROTECTED_BRANCHES='main?'
(
  cd "$tmp/globdir"
  if llmctx_policy_is_protected mainx; then
    fail "an entry holding ? was matched against the files of the current directory"
  fi
  llmctx_policy_is_protected 'main?' || fail "an entry holding ? did not name itself"
)
unset LLMCTX_PROTECTED_BRANCHES

# The list for a caller that needs one even when the branch keys do not
# resolve (#396, #484): read from each source in the resolver's order, passing
# over a value of only spaces, else the default; it then returns 1 and keeps
# the error.
prepo="$tmp/protected-list"
git init -q -b main "$prepo"
pfile="$prepo/.llmctx.json"
llmctx_policy_protected_list "$prepo" || fail "the list did not resolve with no policy: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_PROTECTED_BRANCHES" "main master"
assert_eq "$LLMCTX_PROTECTED_BRANCHES_SOURCE" built-in
printf '%s\n' '{"schemaVersion":1,"protectedBranches":["stage"]}' >"$pfile"
llmctx_policy_protected_list "$prepo" || fail "the list did not resolve from the file: $LLMCTX_POLICY_ERROR"
assert_eq "$LLMCTX_PROTECTED_BRANCHES" stage
assert_eq "$LLMCTX_PROTECTED_BRANCHES_SOURCE" repo-policy
protected_list_falls_back() { # <list> <source> <error fragment> <case>
  if llmctx_policy_protected_list "$prepo"; then
    fail "$4: the list resolved, as '$LLMCTX_PROTECTED_BRANCHES'"
  fi
  assert_eq "$LLMCTX_PROTECTED_BRANCHES" "$1"
  assert_eq "$LLMCTX_PROTECTED_BRANCHES_SOURCE" "$2"
  [[ "$LLMCTX_POLICY_ERROR" == *"$3"* ]] || fail "$4: the error was not kept: $LLMCTX_POLICY_ERROR"
}
git -C "$prepo" config --local llmctx.branchPolicy sometimes
why="invalid resolved branchPolicy: sometimes"
protected_list_falls_back stage "$pfile, read directly because $why" "$why" "a bad branchPolicy"
git -C "$prepo" config --local llmctx.protectedBranches "trunk"
protected_list_falls_back trunk "repo-local git config, read directly because $why" "$why" "a bad branchPolicy with a local list"
git -C "$prepo" config --local --unset llmctx.branchPolicy
git -C "$prepo" config --local llmctx.protectedBranches " "
why="resolved protectedBranches holds no branch name"
protected_list_falls_back stage "$pfile, read directly because $why" "$why" "a local list of only spaces"
rm -f "$pfile"
git config --global llmctx.protectedBranches "rel"
git -C "$prepo" config --local llmctx.branchPolicy sometimes
why="invalid resolved branchPolicy: sometimes"
protected_list_falls_back rel "global git config, read directly because $why" "$why" "a bad branchPolicy with a global list"
git config --global --unset llmctx.protectedBranches
protected_list_falls_back "main master" "built-in, because $why" "$why" "a bad branchPolicy with no list"
printf '%s\n' '{"schemaVersion":1,' >"$pfile"
git -C "$prepo" config --local --unset llmctx.branchPolicy
git -C "$prepo" config --local --unset llmctx.protectedBranches
if llmctx_policy_protected_list "$prepo"; then
  fail "a policy file that does not parse resolved, as '$LLMCTX_PROTECTED_BRANCHES'"
fi
assert_eq "$LLMCTX_PROTECTED_BRANCHES" "main master"

echo "policy tests: passed"
