"""Ask Gemini for a read-only second opinion in one direct API call.

The model gets the brief and the named files as text, and no tools: no
function calling, no code execution, no search grounding. It cannot read,
run or write anything, so it is read-only by construction.

Before anything is sent, the script stops when the repository's work context
forbids code egress, when it does not say and the user has not approved
(--context-approved), when the request is over --max-bytes, or when
GEMINI_API_KEY is not set. Run it from the repository root.

Of the work-context file it checks only that the binding names an existing
absolute path, that the file parses as TOML, that [ai] is a table and that
allow_code_egress is a boolean or absent. `agent-harness models check`, which
the skill runs first, validates the other fields it reads; this script does
not replace it.
"""

import argparse
import os
import subprocess
import sys

SYSTEM = (
    "You are giving an independent, read-only second opinion. You have no tools: "
    "answer only from the brief and the files below. Give findings with file:line "
    "evidence, mark each verified or inferred, and end with a one-line verdict."
)


def die(message):
    print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def git(*args):
    """Run git on the repository in the current directory.

    git's repo-local variables, such as GIT_DIR, are cleared first, as
    bin/lib/context-policy.sh does: one inherited from a hook or a shell would
    make git read another repository's binding.
    """
    names = subprocess.run(["git", "rev-parse", "--local-env-vars"],
                           capture_output=True, text=True).stdout.split()
    env = {k: v for k, v in os.environ.items() if k not in names}
    return subprocess.run(["git", *args], capture_output=True, text=True, env=env)


def check_context(approved):
    """Apply the work context's code-egress rule, whatever the model's declaration."""
    unreadable = "cannot read llmctx.contextProfile from git config: stop"
    raw = git("config", "--get", "llmctx.contextProfile")
    # Exit 1 is "not set". Any other failure, such as a config file git cannot
    # parse, could hide a binding, so it stops rather than counting as unbound.
    if raw.returncode not in (0, 1):
        die(unreadable)
    # The binding belongs to a repository. Outside one there is nothing to
    # check, and the files sent may still come from a bound repository.
    if git("rev-parse", "--is-inside-work-tree").returncode != 0:
        die("run this from inside the repository whose content you send: stop")
    if raw.returncode == 1:
        return
    value = raw.stdout.rstrip("\n")
    if value.startswith(":(optional)"):
        # git skips an :(optional) value whose file is missing, and returns an
        # earlier value from a wider scope, or none. The last value is still the
        # binding and its file has gone, so expand it here and require it.
        prefix = len(":(optional)")
        result = git("-c", "llmctx.contextprofileoptional=" + value[prefix:],
                     "config", "--path", "--get", "llmctx.contextprofileoptional")
        if result.returncode != 0:
            die(unreadable)
        path = result.stdout.rstrip("\n")
        if os.path.isabs(path) and not os.path.isfile(path):
            die("llmctx.contextProfile is an :(optional) path whose work-context file is missing: stop")
    else:
        # A path git cannot expand, such as an unknown ~user, fails here.
        result = git("config", "--path", "--get", "llmctx.contextProfile")
        if result.returncode != 0:
            die(unreadable)
        # An empty value is invalid, not unbound: it may override a wider binding.
        path = result.stdout.rstrip("\n")
    # Only git's trailing newline is dropped, as the shell loader's $(...) does,
    # so a path with a leading space is not absolute here either.
    invalid = "the work-context file named by llmctx.contextProfile is unreadable or invalid: stop"
    if not os.path.isabs(path) or not os.path.isfile(path):
        die(invalid)
    try:
        import tomllib
    except ImportError:
        die("reading the work-context file needs Python 3.11 or newer")
    try:
        with open(path, "rb") as stream:
            ai = tomllib.load(stream).get("ai", {})
        egress = ai.get("allow_code_egress") if isinstance(ai, dict) else "invalid"
    except Exception:
        # A parser error can quote the file. Never echo private contents.
        die(invalid)
    if egress is not None and type(egress) is not bool:
        die(invalid)
    # The data rule of #751: egress allowed runs, egress off stops, and a
    # context that does not say asks.
    if egress is False:
        die("this repository's work context does not allow code egress: stop")
    if egress is None and not approved:
        die("this repository's work context does not say whether code may leave this "
            "machine: ask the user before sending its content to Google, then rerun "
            "with --context-approved")


def build_contents(brief, paths, max_bytes):
    parts = [brief]
    for path in paths:
        try:
            with open(path, "rb") as stream:
                text = stream.read().decode("utf-8")
        except UnicodeDecodeError:
            die(f"{path} is not UTF-8 text")
        except OSError as error:
            die(f"cannot read {path}: {error.strerror}")
        parts.append(f"--- file: {path} ---\n{text}\n--- end of file: {path} ---")
    contents = "\n\n".join(parts)
    size = len(contents.encode("utf-8"))
    if size > max_bytes:
        die(f"would send {size} bytes, over the limit of {max_bytes}. Send less, or ask "
            "the user before raising --max-bytes")
    return contents


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--model", required=True)
    parser.add_argument("--brief", required=True)
    parser.add_argument("--file", action="append", default=[], help="a text file to attach")
    parser.add_argument("--max-bytes", type=int, default=200_000)
    parser.add_argument("--context-approved", action="store_true",
                        help="the user approved sending this repository's content to Google")
    args = parser.parse_args()

    check_context(args.context_approved)
    contents = build_contents(args.brief, args.file, args.max_bytes)
    key = os.environ.get("GEMINI_API_KEY")
    if not key:
        die("GEMINI_API_KEY is not set")

    from google import genai
    from google.genai import types

    # A billed call: no SDK retries, so a lost response is not charged twice.
    # The Gemini API endpoint is pinned: GOOGLE_GENAI_USE_VERTEXAI and
    # GOOGLE_GEMINI_BASE_URL would otherwise send the content elsewhere.
    client = genai.Client(
        api_key=key,
        vertexai=False,
        http_options=types.HttpOptions(
            base_url="https://generativelanguage.googleapis.com/",
            retry_options=types.HttpRetryOptions(attempts=1)),
    )
    response = client.models.generate_content(
        model=args.model,
        contents=contents,
        config=types.GenerateContentConfig(system_instruction=SYSTEM),
    )
    usage = response.usage_metadata
    if usage is not None:
        counts = [getattr(usage, name, None) or 0 for name in (
            "prompt_token_count", "candidates_token_count",
            "thoughts_token_count", "total_token_count")]
        print("tokens: prompt {}, answer {}, thinking {}, total {}".format(*counts),
              file=sys.stderr)
    if not response.text:
        reason = response.candidates[0].finish_reason if response.candidates else None
        die(f"no answer (finish reason: {reason}, prompt feedback: {response.prompt_feedback})")
    print(response.text)


if __name__ == "__main__":
    main()
