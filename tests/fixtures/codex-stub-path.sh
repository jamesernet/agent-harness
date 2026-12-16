# shellcheck shell=bash
# shellcheck disable=SC2154  # $tmp is the sourcing test's
# Sourced by a test that asserts doctor reports a healthy machine; needs $tmp.
#
# doctor asks Codex whether its hook is trusted (codex-hook-trust). A real codex
# would be asked about the test's throwaway home, where nothing is trusted, and
# the check would fail on any machine with Codex installed. There a stub answers
# instead, reporting the hook trusted. Where codex is not installed, as on CI,
# nothing changes: the check says "not checked", and the test covers that path.
if command -v codex >/dev/null 2>&1; then
  mkdir -p "$tmp/stub-bin"
  cp "$(dirname "${BASH_SOURCE[0]}")/codex-app-server-stub.sh" "$tmp/stub-bin/codex"
  chmod +x "$tmp/stub-bin/codex"
  export PATH="$tmp/stub-bin:$PATH"
fi
