# Use an explicit dialect without loading interactive shell configuration.
set shell := ["bash", "--noprofile", "--norc", "-eu", "-o", "pipefail", "-c"]

# Run the same required verification used by contributors and agents.
check:
    @command -v uv >/dev/null || { echo "just check requires uv; a skipped Python suite is not a pass" >&2; exit 1; }
    bin/lint-skills.sh
    bin/vendor-check.sh
    tests/run.sh
    pre-commit run --all-files

# Example: just probe grab --agent claude --model sonnet
# Run one skill's scenario probes on a named model, locally; starts a real agent (#483).
[positional-arguments]
probe skill *args:
    python3 tests/skill-scenarios/evaluate.py run --skill "$@"
