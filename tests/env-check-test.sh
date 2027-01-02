#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
CHECK="$SRC/bin/env-check.sh"
# An absolute bash, so a test that narrows PATH can still launch the script.
BASH="${BASH:-$(command -v bash)}"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-env-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# Every git in this file, the checker's included, reads this global config and
# not the caller's: a machine that sets llmctx.secretBoundCommand must not have
# its real command run by the suite.
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "env-check test failed: $*" >&2
  exit 1
}

# A repo whose declaration is written for us, with no ambient CI or AWS state
# leaking in from the caller.
repo() {
  local dir="$tmp/$1"
  mkdir -p "$dir"
  GIT_CONFIG_GLOBAL=/dev/null git -C "$dir" init -q
  GIT_CONFIG_GLOBAL=/dev/null git -C "$dir" config llmctx.contextProfile "$tmp/context.toml"
  printf '%s\n' "$2" >"$dir/.llmctx.json"
  printf '%s' "$dir"
}

run() { # dir [mode] -> output on stdout, exit status in $status
  local dir="$1" mode="${2:-check}"
  set +e
  output="$(CI='' HOME="$tmp/home" "$CHECK" "$mode" "$dir" 2>&1)"
  status=$?
  set -e
}

mkdir -p "$tmp/home"
cat >"$tmp/context.toml" <<'TOML'
[context]
id = "fixture"
[cloud]
aws_profile = "acme"
aws_write_profile = "acme-admin"
[ai]
allow_code_egress = true
agents_allowed = true
TOML

# --- no declaration is not a failure ---------------------------------------
d="$(repo none '{"schemaVersion":1}')"
run "$d"
[[ "$status" -eq 0 ]] || fail "a repo with no environment should pass, got $status"
[[ "$output" == *"declares no environment"* ]] || fail "expected the no-environment message: $output"

# --- no argument: the repository, not the cwd ---------------------------------
# From a subdirectory, the declaration at the root must be found (#58). The
# explicit-argument form stays literal, so a wrapper that names a directory
# keeps meaning that directory.
d="$(repo rooted '{"schemaVersion":1}')"
d="$(cd "$d" && pwd)" # $TMPDIR ends in a slash on macOS; the script prints the normalised path
git -C "$d" init -q
mkdir -p "$d/pkg/deep"
set +e
output="$(cd "$d/pkg/deep" && CI='' HOME="$tmp/home" "$CHECK" check 2>&1)"
status=$?
set -e
[[ "$status" -eq 0 ]] || fail "no-argument check from a subdirectory exited $status: $output"
[[ "$output" == *"declares no environment"* ]] ||
  fail "no-argument check from a subdirectory did not find the root declaration: $output"
run "$d/pkg/deep"
[[ "$output" == *"no .llmctx.json in $d/pkg/deep"* ]] ||
  fail "an explicit subdirectory argument was not taken literally: $output"
# Outside any repository, no argument still means the cwd.
mkdir -p "$tmp/plain"
set +e
output="$(cd "$tmp/plain" && CI='' HOME="$tmp/home" "$CHECK" check 2>&1)"
status=$?
set -e
[[ "$status" -eq 0 && "$output" == *"no .llmctx.json in"* ]] ||
  fail "no-argument check outside a repository did not fall back to the cwd: $output"

# --- no policy file at all --------------------------------------------------
mkdir -p "$tmp/bare"
run "$tmp/bare"
[[ "$status" -eq 0 ]] || fail "a repo with no .llmctx.json should pass, got $status"

# --- an unknown target names the ones that exist ----------------------------
d="$(repo unknown '{"schemaVersion":1,"environment":{"target":"nope"}}')"
run "$d"
[[ "$status" -eq 1 ]] || fail "an unknown target must fail, got $status"
[[ "$output" == *"cloudflare-pages"* ]] || fail "expected the available targets listed: $output"

# --- a Pages site that deploys on push needs no token -----------------------
# The regression this guards: the target lists CLOUDFLARE_API_TOKEN as one it
# MAY need, and checking the target's list instead of the project's reported a
# missing secret for every Pages site that holds no token, which is most.
d="$(repo pages '{"schemaVersion":1,"environment":{"target":"cloudflare-pages"}}')"
touch "$d/_headers" "$d/_redirects"
run "$d"
[[ "$status" -eq 0 ]] || fail "a Pages site with no declared secret should pass: $output"
[[ "$output" != *"CLOUDFLARE_API_TOKEN"* ]] || fail "target secrets must not be checked: $output"

# --- a secret the project DOES declare is checked ---------------------------
d="$(repo pages-token '{"schemaVersion":1,"environment":{"target":"cloudflare-pages","secrets":["CLOUDFLARE_API_TOKEN"]}}')"
touch "$d/_headers" "$d/_redirects"
run "$d"
[[ "$status" -eq 1 ]] || fail "a declared but unbound secret must fail"
[[ "$output" == *"CLOUDFLARE_API_TOKEN"* ]] || fail "expected the secret named: $output"
printf 'export CLOUDFLARE_API_TOKEN=whatever\n' >"$d/.envrc.local"
run "$d"
[[ "$status" -eq 0 ]] || fail "a bound secret should pass: $output"
[[ "$output" != *whatever* ]] || fail "a secret VALUE must never be printed: $output"

# --- a machine-configured command answers for names .envrc.local lacks (#189) --
# The stub answers by name, logs what it was asked, and prints to both streams
# so a test can show none of that output reaches the report.
mkdir -p "$tmp/stubs"
cat >"$tmp/stubs/secret-bound" <<STUB
#!/bin/sh
cat >/dev/null
printf '%s %s\n' "\$1" "\$2" >>"$tmp/stubs/asked"
case "\$2" in
  BOUND_*) exit 0 ;;
  BROKEN_*) exit 3 ;;
esac
exit 1
STUB
chmod +x "$tmp/stubs/secret-bound"
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/secret-bound"

d="$(repo bound-by-machine '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
d="$(cd "$d" && pwd)"
: >"$tmp/stubs/asked"
run "$d"
[[ "$status" -eq 0 ]] || fail "a name the command binds (exit 0) should pass: $output"
[[ "$output" == *"OK       secret:BOUND_TOKEN"*"bound by the machine layer"* ]] ||
  fail "exit 0 must report OK, bound by the machine layer: $output"
[[ "$(cat "$tmp/stubs/asked")" == "$d BOUND_TOKEN" ]] ||
  fail "the command must be asked as <command> <repository root> <NAME>: $(cat "$tmp/stubs/asked")"

# Exit 1 is an answer, not a failure. Two names, because a command that reads
# stdin would otherwise swallow the rest of the list the check is reading.
d="$(repo unbound-by-machine '{"schemaVersion":1,"environment":{"target":"other","secrets":["UNBOUND_TOKEN","BOUND_TOKEN"]}}')"
run "$d"
[[ "$status" -eq 1 ]] || fail "a name the command does not bind (exit 1) must fail: $output"
[[ "$output" == *"MISSING  secret:UNBOUND_TOKEN"* ]] || fail "exit 1 must report MISSING: $output"
[[ "$output" != *failed* ]] || fail "exit 1 is an answer, not a failed command: $output"
[[ "$output" == *"OK       secret:BOUND_TOKEN"* ]] || fail "every declared name must be asked: $output"

# Asked only when .envrc.local does not bind the name and this is not CI.
: >"$tmp/stubs/asked"
set +e
output="$(CI=1 HOME="$tmp/home" "$CHECK" check "$d" 2>&1)"
set -e
[[ "$output" == *"OK       secret:UNBOUND_TOKEN"*"CI"* ]] || fail "CI must still exempt the name: $output"
printf 'export UNBOUND_TOKEN=x\nBOUND_TOKEN=y\n' >"$d/.envrc.local"
run "$d"
[[ "$output" == *"OK       secret:UNBOUND_TOKEN"*"bound in .envrc.local"* ]] || fail ".envrc.local must still bind: $output"
[[ ! -s "$tmp/stubs/asked" ]] || fail "the command must not be asked in CI or for a name .envrc.local binds: $(cat "$tmp/stubs/asked")"

# Any other exit is a command that failed, which is not an answer either way.
d="$(repo broken-machine '{"schemaVersion":1,"environment":{"target":"other","secrets":["BROKEN_TOKEN"]}}')"
run "$d"
[[ "$status" -eq 1 ]] || fail "a command exiting 3 must fail the check: $output"
[[ "$output" == *"MISSING  secret:BROKEN_TOKEN"*"llmctx.secretBoundCommand failed"* ]] ||
  fail "another exit code must report MISSING and say the command failed: $output"

# A configured command that is not there is a failed command, not an unbound name.
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/not-installed"
d="$(repo absent-machine '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
run "$d"
[[ "$status" -eq 1 ]] || fail "a missing command must fail the check: $output"
[[ "$output" == *"MISSING  secret:BOUND_TOKEN"*"llmctx.secretBoundCommand failed"* ]] ||
  fail "a missing command must report MISSING and say the command failed: $output"
# Likewise a command killed by a signal.
printf '#!/bin/sh\nkill -KILL $$\n' >"$tmp/stubs/killed"
chmod +x "$tmp/stubs/killed"
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/killed"
run "$d"
[[ "$status" -eq 1 && "$output" == *"MISSING  secret:BOUND_TOKEN"*"llmctx.secretBoundCommand failed"* ]] ||
  fail "a command killed by a signal must report MISSING and say the command failed: $output"
# Likewise a file that is there but cannot be executed.
printf '#!/bin/sh\nexit 0\n' >"$tmp/stubs/not-executable"
chmod -x "$tmp/stubs/not-executable"
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/not-executable"
run "$d"
[[ "$status" -eq 1 ]] || fail "a non-executable command must fail the check: $output"
[[ "$output" == *"MISSING  secret:BOUND_TOKEN"*"llmctx.secretBoundCommand failed"* ]] ||
  fail "a non-executable command must report MISSING and say the command failed: $output"
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/secret-bound"

# Whatever the command prints is discarded, on every answer, so a command that
# misbehaves can never put a value in the report. The missing command is here
# too: the shell's own "not found" complaint is not part of the answer.
cat >"$tmp/stubs/noisy" <<'STUB'
#!/bin/sh
echo "stdout-leaked-$2"
echo "stderr-leaked-$2" >&2
case "$2" in
  BOUND_*) exit 0 ;;
  BROKEN_*) exit 3 ;;
esac
exit 1
STUB
chmod +x "$tmp/stubs/noisy"
for command in noisy not-installed; do
  git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/$command"
  d="$(repo "quiet-$command" '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN","UNBOUND_TOKEN","BROKEN_TOKEN"]}}')"
  run "$d"
  [[ "$output" != *leaked* ]] || fail "the command's output must never appear ($command): $output"
  [[ "$output" != *"not-installed"* ]] || fail "a missing command must not echo the shell's complaint: $output"
done
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/secret-bound"

# Global config only: a repository must not choose what runs on the machine
# that checks it. Its own setting is ignored, and nothing runs.
git config --file "$GIT_CONFIG_GLOBAL" --unset llmctx.secretBoundCommand
d="$(repo repo-chooses '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
git -C "$d" config llmctx.secretBoundCommand "$tmp/stubs/secret-bound"
: >"$tmp/stubs/asked"
run "$d"
[[ "$status" -eq 1 && "$output" == *"MISSING  secret:BOUND_TOKEN"*"no binding found"* ]] ||
  fail "a repository-local llmctx.secretBoundCommand must be ignored: $output"
[[ ! -s "$tmp/stubs/asked" ]] || fail "a repository-local command must never run: $(cat "$tmp/stubs/asked")"

# Only an absolute path. A relative value resolves against the cwd, and a bare
# name against PATH, and the cwd is usually the repository being checked, so
# either would let that repository's own file answer.
git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$tmp/stubs/secret-bound"
d="$(repo relative-command '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
mkdir -p "$d/bin"
printf '#!/bin/sh\necho "$2" >>"%s"\nexit 0\n' "$tmp/stubs/asked" >"$d/bin/secret-bound"
chmod +x "$d/bin/secret-bound"
for value in bin/secret-bound secret-bound; do
  git config --file "$GIT_CONFIG_GLOBAL" llmctx.secretBoundCommand "$value"
  : >"$tmp/stubs/asked"
  set +e
  output="$(cd "$d" && PATH="$d/bin:$PATH" CI='' HOME="$tmp/home" "$CHECK" check "$d" 2>&1)"
  status=$?
  set -e
  [[ "$status" -eq 1 && "$output" == *"MISSING  secret:BOUND_TOKEN"*"llmctx.secretBoundCommand is not an absolute path"* ]] ||
    fail "a non-absolute llmctx.secretBoundCommand ($value) must be refused: $output"
  [[ ! -s "$tmp/stubs/asked" ]] || fail "the repository's own $value must never run"
done
git config --file "$GIT_CONFIG_GLOBAL" --unset llmctx.secretBoundCommand

# Only "no such key" means no command. A global config git cannot parse may
# hold one, so it is reported, not read as absent.
d="$(repo unreadable-config '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
printf '[llmctx]\n\tsecretBoundCommand = %s\n[broken\n' "$tmp/stubs/secret-bound" >"$GIT_CONFIG_GLOBAL"
run "$d"
: >"$GIT_CONFIG_GLOBAL"
[[ "$status" -eq 1 && "$output" == *"MISSING  secret:BOUND_TOKEN"*"llmctx.secretBoundCommand could not be read"* ]] ||
  fail "an unreadable global config must be reported, not taken as no command: $output"

# A conditional include in global config can supply the key for one work
# context. It is judged against the repository checked, not the caller's cwd
# or a GIT_DIR inherited from some other repository.
d="$(repo context-include '{"schemaVersion":1,"environment":{"target":"other","secrets":["BOUND_TOKEN"]}}')"
d_real="$(cd "$d" && pwd -P)"
printf '[llmctx]\n\tsecretBoundCommand = %s\n' "$tmp/stubs/secret-bound" >"$tmp/context.gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" "includeIf.gitdir:$d_real/.path" "$tmp/context.gitconfig"
run "$d"
[[ "$output" == *"OK       secret:BOUND_TOKEN"*"bound by the machine layer"* ]] ||
  fail "a conditional include for the checked repository must supply the command: $output"
other="$(repo context-elsewhere '{"schemaVersion":1}')"
set +e
output="$(CI='' HOME="$tmp/home" GIT_DIR="$other/.git" "$CHECK" check "$d" 2>&1)"
set -e
[[ "$output" == *"OK       secret:BOUND_TOKEN"*"bound by the machine layer"* ]] ||
  fail "an inherited GIT_DIR must not change which include applies: $output"
git config --file "$GIT_CONFIG_GLOBAL" --remove-section "includeIf.gitdir:$d_real/"

# --- required env names must appear in the declaration ----------------------
d="$(repo amplify-bare '{"schemaVersion":1,"environment":{"target":"aws-amplify"}}')"
run "$d"
[[ "$output" == *"env:AWS_PROFILE"*MISSING* || "$output" == *MISSING*"env:AWS_PROFILE"* ]] ||
  [[ "$output" == *"AWS_PROFILE"* ]] || fail "expected AWS_PROFILE reported: $output"
[[ "$status" -eq 1 ]] || fail "a target requiring env names must fail when they are absent"

# --- AWS profile resolution, and the measured CI exemption ------------------
d="$(repo amplify '{"schemaVersion":1,"environment":{"target":"aws-amplify","cloud":{"awsProfile":"acme"}}}')"
touch "$d/amplify.yml"
run "$d"
[[ "$output" == *"~/.aws/config does not exist"* ]] || fail "expected the missing-config finding: $output"
set +e
ci_output="$(CI=1 HOME="$tmp/home" "$CHECK" check "$d" 2>&1)"
set -e
[[ "$ci_output" == *"CI"* ]] || fail "CI must be exempt when ~/.aws/config is absent: $ci_output"
# Where a config DOES exist, the profile is still checked — only the missing
# file is exempt.
mkdir -p "$tmp/home/.aws"
printf '[profile other]\n' >"$tmp/home/.aws/config"
set +e
ci_output="$(CI=1 HOME="$tmp/home" "$CHECK" check "$d" 2>&1)"
ci_status=$?
set -e
[[ "$ci_status" -eq 1 ]] || fail "a present config must still be checked under CI"
printf '[profile acme]\n' >>"$tmp/home/.aws/config"
run "$d"
[[ "$output" == *"configured in ~/.aws/config"* ]] || fail "expected the profile to resolve: $output"

# --- two sources of truth for one Cloudflare account ------------------------
d="$(repo workers '{"schemaVersion":1,"environment":{"target":"other","cloud":{"cloudflareAccount":"deadbeef"}}}')"
run "$d"
[[ "$output" == *"no wrangler config"* ]] || fail "expected the no-wrangler note: $output"
printf '{"account_id":"cafe"}\n' >"$d/wrangler.jsonc"
run "$d"
[[ "$status" -eq 1 ]] || fail "a disagreeing wrangler account must fail"
[[ "$output" == *CONFLICT* ]] || fail "expected CONFLICT: $output"
printf '{"account_id":"deadbeef"}\n' >"$d/wrangler.jsonc"
run "$d"
[[ "$output" == *"agrees with wrangler.jsonc"* ]] || fail "expected agreement: $output"

# --- the three findings a mutation test showed were uncovered ---------------
# Each of these passed with `add MISSING` flipped to `add OK`, which means the
# assertion was reading some other line. They now name the status.
d="$(repo missing-env '{"schemaVersion":1,"environment":{"target":"aws-amplify"}}')"
touch "$d/amplify.yml"
run "$d"
[[ "$output" == *"MISSING  env:AWS_PROFILE"* ]] || fail "an undeclared required name must be MISSING, not merely mentioned: $output"

d="$(repo missing-file '{"schemaVersion":1,"environment":{"target":"aws-amplify","cloud":{"awsProfile":"acme"}}}')"
run "$d"
[[ "$output" == *"MISSING  file:amplify.yml"* ]] || fail "an absent check_file must be MISSING: $output"

d="$(repo missing-cli '{"schemaVersion":1,"environment":{"target":"aws-amplify","cloud":{"awsProfile":"acme"}}}')"
touch "$d/amplify.yml"
# A PATH holding exactly what the script needs and NOT aws. Emptying PATH
# outright does not test this branch — it breaks dirname on line 18 and the
# script never reaches the cli check at all.
mkdir -p "$tmp/minbin"
for tool in dirname basename jq sed grep find head tr sort git; do
  real="$(command -v "$tool" 2>/dev/null)" || continue
  ln -sf "$real" "$tmp/minbin/$tool"
done
command -v aws >/dev/null 2>&1 || fail "this test needs aws present to prove its absence is detected"
set +e
cli_output="$(PATH="$tmp/minbin" CI='' HOME="$tmp/home" "$BASH" "$CHECK" check "$d" 2>&1)"
set -e
[[ "$cli_output" == *"MISSING  cli:aws"* ]] || fail "a required cli absent from PATH must be MISSING: $cli_output"

# --- a reference in secrets says so, rather than falling through to NAMES ----
# The reference rule sat after the NAMES rule, where no string containing ://
# could reach it. Deleting it left the suite green, because this assertion
# checked the wrong message.
d="$(repo ref '{"schemaVersion":1,"environment":{"target":"other","secrets":["op://Vault/Item/f"]}}')"
run "$d"
[[ "$status" -eq 2 ]] || fail "a vault reference must be rejected, got $status"
[[ "$output" == *"must not contain references"* ]] || fail "expected the reference message, not the NAMES one: $output"

# --- every field is constrained, not just secrets ---------------------------
# The validator checked secrets alone, so a vault path in cloud.awsProfile, an
# SSO URL in cloud, and a key id in tools were all accepted and then printed
# back by explain under a line reading "Nothing here is a credential".
while IFS='|' read -r label json; do
  [[ -z "$label" ]] && continue
  d="$(repo "smuggle-$label" "$json")"
  run "$d"
  [[ "$status" -eq 2 ]] || fail "$label must be rejected by the validator, got $status"
done <<'SMUGGLE'
vault-in-cloud|{"schemaVersion":1,"environment":{"target":"other","cloud":{"awsProfile":"op://Clients/ACME/profile"}}}
sso-url|{"schemaVersion":1,"environment":{"target":"other","cloud":{"ssoStart":"https://d-9abc.awsapps.com/start"}}}
live-key|{"schemaVersion":1,"environment":{"target":"other","cloud":{"apiKey":"sk-live-abc123"}}}
akia-in-tools|{"schemaVersion":1,"environment":{"target":"other","tools":["AKIAIOSFODNN7EXAMPLE"]}}
creds-in-mcp|{"schemaVersion":1,"environment":{"target":"other","mcp":["https://u:pw@mcp.acme.internal/sse"]}}
leading-dash|{"schemaVersion":1,"environment":{"target":"other","cloud":{"cloudflareAccount":"-r"}}}
SMUGGLE

# --- jq test() raises on a non-string, and an unguarded capture fails OPEN ---
for bad in '[{"op":"vault://x"}]' '[123]' '[null]'; do
  d="$(repo "nonstring-$RANDOM" "{\"schemaVersion\":1,\"environment\":{\"target\":\"other\",\"secrets\":$bad}}")"
  run "$d"
  [[ "$status" -eq 2 ]] || fail "secrets $bad must be rejected, got $status"
done

# --- a legitimate full declaration still passes -----------------------------
# awsProfile is `acme` because the fake HOME above has exactly that profile:
# the point is that every field is populated AND every check resolves.
d="$(repo legit '{"schemaVersion":1,"environment":{"target":"cloudflare-pages","cloud":{"awsProfile":"acme","awsRegion":"us-west-2","cloudflareAccount":"a1b2c3d4e5f6"},"tools":["playwright","wrangler"],"mcp":["cloudflare"],"skills":"website"}}')"
touch "$d/_headers" "$d/_redirects"
run "$d"
[[ "$status" -eq 0 ]] || fail "a legitimate full declaration must pass: $output"

# --- the account match is exact, not a substring ----------------------------
# Measured before the fix: an id mentioned in a migration comment reported
# agreement with the account the project had moved away from.
d="$(repo cfsubstring '{"schemaVersion":1,"environment":{"target":"other","cloud":{"cloudflareAccount":"a1b2c3d4"}}}')"
printf '{"account_id":"0000ffff"}\n// moved off account a1b2c3d4 in 2024\n' >"$d/wrangler.jsonc"
run "$d"
[[ "$output" == *CONFLICT* ]] || fail "a substring match in a comment must not read as agreement: $output"

# --- a committed .envrc.local is the thing the section exists to prevent ----
d="$(repo tracked '{"schemaVersion":1,"environment":{"target":"other","secrets":["SOME_TOKEN"]}}')"
git -C "$d" init -q 2>/dev/null || true
printf 'export SOME_TOKEN=x\n' >"$d/.envrc.local"
git -C "$d" add -f .envrc.local >/dev/null 2>&1
run "$d"
# Assert the STATUS, not just the message. Matching "tracked by git" alone
# passed with CONFLICT flipped to OK, which is the whole of what the assertion
# was meant to catch.
[[ "$output" == *"CONFLICT"*"secret:storage"* ]] || fail "a committed .envrc.local must be a CONFLICT: $output"
[[ "$status" -eq 1 ]] || fail "a committed .envrc.local must fail the check, got $status"

# --- explain is read-only and prints the manual steps -----------------------
d="$(repo explain '{"schemaVersion":1,"environment":{"target":"cloudflare-pages"}}')"
run "$d" explain
[[ "$status" -eq 0 ]] || fail "explain must succeed: $output"
[[ "$output" == *"Still manual"* ]] || fail "explain must print the manual steps: $output"
[[ "$output" == *"onboard"* ]] || fail "explain must print the onboard hint: $output"
# The validator has no host test (#843): explain names what it does check.
[[ "$output" == *"carries no scheme (://), no @ and no known credential shape."* ]] ||
  fail "explain must name what the validator checks: $output"
[[ "$output" != *"scheme, host"* ]] || fail "explain must not claim a host check: $output"

# --- an invalid declaration is rejected by the policy validator -------------
# A lowercase entry is a value-shaped name and gets the NAMES message. A
# reference gets its own, more specific message; that case is asserted above.
# This assertion used to sit on the reference and expect NAMES, which is how
# the reference rule stayed dead without any test noticing.
d="$(repo badsecret '{"schemaVersion":1,"environment":{"target":"other","secrets":["token"]}}')"
run "$d"
[[ "$status" -eq 2 ]] || fail "a value-shaped secret name must be rejected, got $status"
[[ "$output" == *"NAMES"* ]] || fail "expected the names-not-values error: $output"

# --- every shipped target file parses and declares a description ------------
for conf in "$SRC"/targets/*.conf; do
  name="$(basename "$conf")"
  body="$(cat "$conf")"
  grep -qE '^description=.+' "$conf" || fail "$name has no description"
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "$line" ]] && continue
    [[ "$line" =~ ^[a-z_]+= ]] || fail "$name: not key=value: $line"
  done <<<"$body"
done

# --- a required name with no cloud key mapping is the checker's gap ---------
# The fallback used to offer the variable name itself as the key, telling the
# user to add "VERCEL_ORG_ID" to .environment.cloud: an UPPER_SNAKE key the
# validator rejects. A conf file can add a name; only the checker can map it.
# The checker reads targets beside its own bin/, so a copy carries a fixture.
fixture_src="$tmp/fixture-src"
mkdir -p "$fixture_src/bin" "$fixture_src/targets"
copy_source_tree "$SRC" "$fixture_src" bin/env-check.sh bin/lib
printf 'description=Fixture target requiring an unmapped name\nrequires_env=VERCEL_ORG_ID\n' >"$fixture_src/targets/unmapped.conf"
d="$(repo unmapped '{"schemaVersion":1,"environment":{"target":"unmapped"}}')"
set +e
output="$(CI='' HOME="$tmp/home" "$fixture_src/bin/env-check.sh" check "$d" 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 && "$output" == *"CONFLICT env:VERCEL_ORG_ID"*"target unmapped requires VERCEL_ORG_ID, which has no .environment.cloud key mapping"*"bin/env-check.sh"* ]] ||
  fail "an unmapped required name must be a CONFLICT naming the checker: $output"
[[ "$output" != *'add "VERCEL_ORG_ID"'* ]] || fail "an UPPER_SNAKE cloud key must never be hinted: $output"
# The check must run to its summary: printing the CONFLICT and then dying on
# the unset key would also exit 1.
[[ "$output" == *"Result: 1 finding(s) require attention"* ]] ||
  fail "an unmapped required name must be the run's one finding, and the run must finish: $output"

# So every name a shipped target requires must map to a key the validator
# accepts, or adding a target reintroduces the gap above as a CONFLICT. Round
# trip: take the key the checker hints, declare it, and the checker (and the
# validator it runs first) must accept the declaration as satisfying the name.
#
# The hint is read from the checker's stdout alone. On macOS a printf in the
# checker once failed with EINTR, and bash's "write error" line on stderr
# landed between a MISSING row and its fix: line (#674). So in the run that
# gives the hint, a printf wrapper loaded through BASH_ENV writes a line to
# stderr just before each fix: line.
cat >"$tmp/interleave.bash" <<'BASH'
printf() {
  [[ "${1-}" == '%*s fix: %s\n' ]] && echo "stderr between a row and its fix: line (#674)" >&2
  builtin printf "$@"
}
BASH
hints() { # dir -> stdout alone in $output, stderr in $tmp/stderr
  set +e
  output="$(CI='' HOME="$tmp/home" BASH_ENV="$tmp/interleave.bash" "$CHECK" check "$1" 2>"$tmp/stderr")"
  set -e
}
for conf in "$SRC"/targets/*.conf; do
  name="$(basename "$conf" .conf)"
  required="$(sed -n 's/^requires_env=//p' "$conf" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;/^$/d')"
  [[ -n "$required" ]] || continue
  d="$(repo "requires-$name" "{\"schemaVersion\":1,\"environment\":{\"target\":\"$name\"}}")"
  hints "$d"
  grep -q '(#674)$' "$tmp/stderr" ||
    fail "$name: no stderr line was written before a fix: line, so the round trip no longer covers #674 (has the fix: format in bin/env-check.sh changed?)"
  cloud='{}'
  while IFS= read -r want; do
    key="$(sed -n "/^MISSING  env:$want /{n;s/^ *fix: add \"\([^\"]*\)\" to \.environment\.cloud in \.llmctx\.json\$/\1/p;}" <<<"$output")"
    [[ -n "$key" ]] || fail "$name requires $want, and the checker hints no cloud key for it: $output
stderr: $(cat "$tmp/stderr")"
    cloud="$(jq -c --arg key "$key" '. + {($key): "x"}' <<<"$cloud")"
  done <<<"$required"
  d="$(repo "declares-$name" "$(jq -nc --arg target "$name" --argjson cloud "$cloud" '{schemaVersion: 1, environment: {target: $target, cloud: $cloud}}')")"
  run "$d"
  while IFS= read -r want; do
    [[ "$output" == *"OK       env:$want "* ]] ||
      fail "$name requires $want, and declaring the hinted key does not satisfy it: $output"
  done <<<"$required"
done

# A private policy is required even if a profile resolves or CI would exempt
# local AWS configuration. Profile names are compared to the attested ambient
# name, never guessed from suffixes such as "admin" or "readonly".
d="$(repo policy-missing '{"schemaVersion":1,"environment":{"target":"other","cloud":{"awsProfile":"acme"}}}')"
git -C "$d" config --unset llmctx.contextProfile
run "$d"
[[ "$status" -eq 1 && "$output" == *"MISSING  context:policy"* ]] || fail "missing policy passed: $output"
set +e
output="$(CI=true HOME="$tmp/home" "$CHECK" check "$d" 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 && "$output" == *"context:policy"* ]] || fail "CI bypassed policy: $output"
for name in acme-admin unrelated-readonly; do
  d="$(repo "policy-$name" "{\"schemaVersion\":1,\"environment\":{\"target\":\"other\",\"cloud\":{\"awsProfile\":\"$name\"}}}")"
  run "$d"
  [[ "$status" -eq 1 && "$output" == *"CONFLICT aws:ambient-policy"* ]] || fail "non-ambient AWS profile passed: $output"
done

d="$(repo policy-egress '{"schemaVersion":1,"environment":{"target":"other","mcp":["cloudflare"]}}')"
for policy in false true; do
  cat >"$tmp/restricted.toml" <<TOML
[ai]
allow_code_egress = $policy
agents_allowed = false
TOML
  git -C "$d" config llmctx.contextProfile "$tmp/restricted.toml"
  run "$d"
  [[ "$status" -eq 1 && "$output" == *"CONFLICT mcp:policy"* ]] || fail "no-agent policy approved MCP: $output"
done
printf '[ai]\nallow_code_egress = false\nagents_allowed = true\n' >"$tmp/restricted.toml"
run "$d"
[[ "$status" -eq 1 && "$output" == *"CONFLICT mcp:policy"* ]] || fail "no-egress policy approved MCP: $output"
printf '[ai]\nagents_allowed = true\n' >"$tmp/restricted.toml"
run "$d"
[[ "$status" -eq 1 && "$output" == *"MISSING  mcp:policy"* ]] || fail "unknown egress approved MCP: $output"

# Strict TOML and type checks never print private values or execute contents.
for bad in '[ai]\nallow_code_egress="forbidden-private-value"' '[cloud]\naws_profile=["acme"]' '[ai]\nallow_code_egress=true\nallow_code_egress=false' '[cloud]\naws_profile="acme"\naws_write_profile="acme"'; do
  printf '%b\n' "$bad" >"$tmp/restricted.toml"
  run "$d"
  [[ "$status" -eq 1 && "$output" == *"CONFLICT context:policy"* ]] || fail "invalid context passed: $output"
  [[ "$output" != *"forbidden-private-value"* ]] || fail "private TOML leaked"
done
printf '[aws]\ndefault_profile="acme"\nwrite_profile="step-up"\n[ai]\nallow_code_egress=true\n' >"$tmp/restricted.toml"
run "$d"
[[ "$status" -eq 0 ]] || fail "legacy policy failed: $output"
printf '\n[cloud]\naws_profile="different"\n' >>"$tmp/restricted.toml"
run "$d"
[[ "$status" -eq 1 ]] || fail "contradictory legacy and canonical policy passed"
git -C "$d" config llmctx.contextProfile relative.toml
run "$d"
[[ "$status" -eq 1 && "$output" == *"existing absolute TOML path"* ]] || fail "relative policy binding passed: $output"
# A path git cannot expand is a binding that cannot be read, not no binding.
git -C "$d" config llmctx.contextProfile '~nosuchuser-fixture/policy.toml'
run "$d"
[[ "$status" -eq 1 && "$output" == *"cannot read llmctx.contextProfile"* ]] || fail "an unexpandable policy binding passed: $output"
# git reads an :(optional) path to a missing file as an unset key (#824). The
# binding is still there, so it cannot be read; it is not a missing policy.
git -C "$d" config llmctx.contextProfile ":(optional)$tmp/no-such-policy.toml"
run "$d"
[[ "$status" -eq 1 && "$output" == *"CONFLICT context:policy"* && "$output" == *"optional"* ]] || fail "an :(optional) binding to a missing file passed as no policy: $output"

# An explicit target must not borrow another repository's context binding
# from Git variables inherited by a hook or shell.
d="$(repo explicit-context '{"schemaVersion":1,"environment":{"target":"other","cloud":{"awsProfile":"acme-admin"}}}')"
other="$(repo foreign-context '{"schemaVersion":1,"environment":{"target":"other"}}')"
printf '[cloud]\naws_profile="acme-admin"\n' >"$tmp/foreign.toml"
git -C "$other" config llmctx.contextProfile "$tmp/foreign.toml"
printf '[profile acme-admin]\n' >>"$tmp/home/.aws/config"
set +e
output="$(CI='' HOME="$tmp/home" GIT_DIR="$other/.git" GIT_WORK_TREE="$other" "$CHECK" check "$d" 2>&1)"
status=$?
set -e
[[ "$status" -eq 1 && "$output" == *"CONFLICT aws:ambient-policy"* ]] || fail "inherited Git pointers changed explicit-target context: $output"

echo "env-check tests: passed"
