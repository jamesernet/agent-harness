#!/usr/bin/env bash
set -euo pipefail

# get-second-opinion asks Gemini through one direct API call (#775). The call
# must carry no tools, and the script must stop before sending anything when
# the work context forbids code egress, when a bound context has not been
# approved, when the request is over the size limit, or when there is no key.
# A stub google-genai package records what would have been sent; nothing here
# touches the network.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
ASK="$SRC/skills/get-second-opinion/scripts/ask_gemini.py"

fail() {
  echo "second-opinion gemini test failed: $*" >&2
  exit 1
}

if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
  echo "second-opinion gemini tests: skipped (needs python3 3.11 or newer)"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The stub records the client's options and the request, and answers.
mkdir -p "$tmp/stub/google/genai"
: >"$tmp/stub/google/__init__.py"
cat >"$tmp/stub/google/genai/types.py" <<'PY'
class _Record:
    def __init__(self, **kwargs):
        self.kwargs = kwargs

    def record(self):
        return {k: v.record() if isinstance(v, _Record) else v for k, v in self.kwargs.items()}


class GenerateContentConfig(_Record):
    pass


class HttpOptions(_Record):
    pass


class HttpRetryOptions(_Record):
    pass
PY
cat >"$tmp/stub/google/genai/__init__.py" <<'PY'
import json
import os
from types import SimpleNamespace

from . import types


class _Models:
    def __init__(self, client):
        self.client = client

    def generate_content(self, **kwargs):
        record = dict(kwargs)
        record["config"] = kwargs["config"].record()
        record["client"] = self.client
        with open(os.environ["STUB_LOG"], "w") as stream:
            json.dump(record, stream)
        usage = SimpleNamespace(prompt_token_count=11, candidates_token_count=7,
                                thoughts_token_count=3, total_token_count=21)
        return SimpleNamespace(text=os.environ.get("STUB_ANSWER", "the stub answer"),
                               usage_metadata=usage, candidates=[], prompt_feedback=None)


class Client:
    def __init__(self, **kwargs):
        options = kwargs.get("http_options")
        self.models = _Models({
            "has_key": bool(kwargs.get("api_key")),
            "vertexai": kwargs.get("vertexai", "unset"),
            "http_options": options.record() if options is not None else None,
        })
PY

repo="$tmp/repo"
git init -q "$repo"
printf 'diff --git a/x b/x\n+changed line\n' >"$tmp/change.diff"
printf '# rules\nkeep it small\n' >"$tmp/AGENTS.md"
key="stub-key-must-not-appear"

# run [env assignments...] -- [script arguments...]
run() {
  local -a envs=()
  while [[ "$1" != "--" ]]; do
    envs+=("$1")
    shift
  done
  shift
  rm -f "$tmp/log.json"
  (cd "${run_dir:-$repo}" && env -u GEMINI_API_KEY -u GOOGLE_API_KEY PYTHONPATH="$tmp/stub" \
    STUB_LOG="$tmp/log.json" ${envs[@]+"${envs[@]}"} python3 "$ASK" "$@" 2>&1) || true
}

sent() { [[ -e "$tmp/log.json" ]]; }

base=(--model gemini-test --brief "Is this change correct?" --file "$tmp/change.diff" --file "$tmp/AGENTS.md")

# 1. No context bound: the request goes out with the brief and both files as
#    text, no tools, and no retries; the answer and the token counts print.
out="$(run GEMINI_API_KEY="$key" GOOGLE_GENAI_USE_VERTEXAI=true GOOGLE_GEMINI_BASE_URL=https://elsewhere.invalid/ -- "${base[@]}")"
sent || fail "an unbound repository sent nothing: $out"
grep -q 'the stub answer' <<<"$out" || fail "the answer was not printed: $out"
grep -q 'tokens: prompt 11, answer 7, thinking 3, total 21' <<<"$out" ||
  fail "the token counts were not printed: $out"
python3 - "$tmp/log.json" <<'PY' || fail "the request was not what it should be: $(cat "$tmp/log.json")"
import json, sys
record = json.load(open(sys.argv[1]))
config = record["config"]
assert record["model"] == "gemini-test", record["model"]
assert record["client"]["has_key"], "no key reached the client"
assert not any(k in config for k in ("tools", "tool_config", "automatic_function_calling")), config
assert record["client"]["http_options"]["retry_options"]["attempts"] == 1, record["client"]
assert record["client"]["vertexai"] is False, record["client"]
assert record["client"]["http_options"]["base_url"] == "https://generativelanguage.googleapis.com/", record["client"]
text = json.dumps(record["contents"])
for needle in ("Is this change correct?", "+changed line", "keep it small", "change.diff", "AGENTS.md"):
    assert needle in text, needle
PY
grep -q "$key" <<<"$out" && fail "the key was printed: $out"

# 2. No key: stop before sending.
out="$(run -- "${base[@]}")"
sent && fail "a run with no key sent a request"
grep -q 'GEMINI_API_KEY is not set' <<<"$out" || fail "a missing key was not named: $out"

# 3. The work context forbids code egress: stop, even with the approval flag.
printf '[ai]\nallow_code_egress = false\n' >"$tmp/no-egress.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/no-egress.toml"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --context-approved)"
sent && fail "a no-egress context sent a request"
grep -q 'does not allow code egress' <<<"$out" || fail "the egress stop was not named: $out"

# 4. The data rule of #751: a context that allows egress sends without asking;
#    one that does not say stops until the user has approved.
printf '[ai]\nallow_code_egress = true\n' >"$tmp/egress.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/egress.toml"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}")"
sent || fail "a context that allows egress sent nothing: $out"
printf '[context]\nid = "unsaid"\n' >"$tmp/unsaid.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/unsaid.toml"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}")"
sent && fail "a context that does not say sent a request without approval"
grep -q -- '--context-approved' <<<"$out" || fail "the unapproved stop did not say how to approve: $out"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --context-approved)"
sent || fail "an approved context that does not say sent nothing: $out"

# 5. An unreadable context file stops without quoting it.
printf '[ai]\nallow_code_egress = "secret-value"\n' >"$tmp/bad.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/bad.toml"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --context-approved)"
sent && fail "an invalid context sent a request"
grep -q 'secret-value' <<<"$out" && fail "the context file's contents were printed: $out"
grep -q 'work-context file' <<<"$out" || fail "the invalid context was not named: $out"

# 5a. A context file that does not parse, a path that does not exist, an
#     empty value and an :(optional) path to a missing file all stop as
#     invalid. An empty local value would otherwise hide a no-egress binding set
#     more widely, and git reads the missing :(optional) file as unset (#824).
printf '[ai secret-marker\n' >"$tmp/unparsable.toml"
for profile in "$tmp/unparsable.toml" "$tmp/missing.toml" "" ":(optional)$tmp/missing.toml"; do
  git -C "$repo" config llmctx.contextProfile "$profile"
  out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --context-approved)"
  sent && fail "the context profile '$profile' sent a request"
  grep -q 'secret-marker' <<<"$out" && fail "the context file's contents were printed: $out"
  grep -q 'work-context file' <<<"$out" || fail "the context profile '$profile' was not named invalid: $out"
done
# Where a wider scope binds a file that allows egress, git skips the missing
# :(optional) value and returns the wider one. The narrower binding still wins.
printf '[ai]\nallow_code_egress = true\n' >"$tmp/wide.toml"
printf '[llmctx]\n\tcontextProfile = %s\n' "$tmp/wide.toml" >"$tmp/wide.gitconfig"
git -C "$repo" config llmctx.contextProfile ":(optional)$tmp/missing.toml"
out="$(run GEMINI_API_KEY="$key" GIT_CONFIG_GLOBAL="$tmp/wide.gitconfig" -- "${base[@]}")"
sent && fail "a missing :(optional) binding over a wider egress-allowed binding sent a request"
grep -q ':(optional) path' <<<"$out" || fail "the missing :(optional) binding was not named: $out"
# A path with a leading space is not absolute, as the shell loader and models
# check read it. The script must not strip the space and send.
for profile in " $tmp/wide.toml" ":(optional) $tmp/wide.toml"; do
  git -C "$repo" config llmctx.contextProfile "$profile"
  out="$(run GEMINI_API_KEY="$key" -- "${base[@]}")"
  sent && fail "the context profile '$profile' was read without its leading space and sent a request"
  grep -q 'work-context file' <<<"$out" || fail "the context profile '$profile' was not named invalid: $out"
done
git -C "$repo" config --unset llmctx.contextProfile

# 5b. A git config that cannot be read stops, rather than passing as unbound.
cp "$repo/.git/config" "$tmp/config.saved"
printf '[broken\n' >>"$repo/.git/config"
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --context-approved)"
sent && fail "an unreadable git config sent a request"
grep -q 'cannot read llmctx.contextProfile' <<<"$out" || fail "the unreadable git config was not named: $out"
cp "$tmp/config.saved" "$repo/.git/config"

# 5c. git's repo-local variables are cleared: GIT_DIR naming another, unbound
#     repository does not hide this one's no-egress binding.
git init -q "$tmp/other"
git -C "$repo" config llmctx.contextProfile "$tmp/no-egress.toml"
out="$(run GEMINI_API_KEY="$key" GIT_DIR="$tmp/other/.git" -- "${base[@]}" --context-approved)"
sent && fail "GIT_DIR pointing elsewhere hid the no-egress binding"
grep -q 'does not allow code egress' <<<"$out" || fail "the binding was not read under GIT_DIR: $out"
git -C "$repo" config --unset llmctx.contextProfile

# 5d. Outside a repository there is no binding to check, so stop.
mkdir "$tmp/outside"
out="$(run_dir="$tmp/outside" GIT_CEILING_DIRECTORIES="$tmp" run GEMINI_API_KEY="$key" -- "${base[@]}")"
sent && fail "a run outside a repository sent a request"
grep -q 'inside the repository' <<<"$out" || fail "the outside-a-repository stop was not named: $out"

# 6. Over the size limit: refuse and say how much it would send; never truncate.
out="$(run GEMINI_API_KEY="$key" -- "${base[@]}" --max-bytes 20)"
sent && fail "an oversize request was sent"
grep -qE 'would send [0-9]+ bytes, over the limit of 20' <<<"$out" ||
  fail "the oversize refusal did not give the size: $out"

# 7. A file that is not UTF-8 text is refused by name.
printf '\377\376binary' >"$tmp/blob.bin"
out="$(run GEMINI_API_KEY="$key" -- --model gemini-test --brief "b" --file "$tmp/blob.bin")"
sent && fail "a binary file was sent"
grep -q 'blob.bin is not UTF-8 text' <<<"$out" || fail "the binary file was not named: $out"

# 8. An empty answer is a failure, not a blank opinion.
out="$(run GEMINI_API_KEY="$key" STUB_ANSWER= -- "${base[@]}")"
grep -q 'no answer' <<<"$out" || fail "an empty answer was not reported: $out"

echo "second-opinion gemini tests passed"
