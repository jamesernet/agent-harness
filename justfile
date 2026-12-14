# Use an explicit dialect without loading interactive shell configuration.
set shell := ["bash", "--noprofile", "--norc", "-eu", "-o", "pipefail", "-c"]

# Run the same required verification used by contributors and agents.
check:
    @command -v uv >/dev/null || { echo "just check requires uv; a skipped Python suite is not a pass" >&2; exit 1; }
    bin/lint-skills.sh
    bin/vendor-check.sh
    tests/run.sh
    pre-commit run --all-files
