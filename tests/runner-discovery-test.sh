#!/usr/bin/env bash
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$SRC" <<'PY'
import json
from datetime import datetime, timezone
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

source = Path(sys.argv[1])
# Shape observed in xai-org/grok-build 2bdd1d6, src/inspect/mod.rs;
# this stub tests the harness contract, not compatibility with a live release.
with tempfile.TemporaryDirectory(prefix="harness-discovery-test.") as temporary:
    root = Path(temporary)
    repo = root / "disposable repo"
    repo.mkdir()
    (repo / "AGENTS.md").write_text("private instructions\n")
    executable = root / "fake grok"
    # The fake runs under the test's own interpreter. Discovery gives it PATH=/bin:/usr/bin,
    # where `env python3` would start macOS's /usr/bin/python3 shim: one possible cause of
    # the success case missing the 10-second default on a macOS CI runner (#594).
    executable.write_text("#!" + sys.executable + """
import json, os
from pathlib import Path
assert 'XAI_API_KEY' not in os.environ
assert 'GROK_HOME' not in os.environ
assert not (Path.home() / '.grok').exists()
print(json.dumps({
    'grokVersion': '0.1.42', 'cwd': str(Path.cwd()), 'projectTrusted': True,
    'projectInstructions': [{'path': str(Path.cwd() / 'AGENTS.md'),
        'scope': 'project', 'fileType': 'agents_md', 'sizeBytes': 21, 'approxTokens': 5}],
    'configSources': {'layers': []}, 'hooks': [], 'skills': [], 'agents': [],
    'plugins': [], 'marketplaces': [], 'mcpServers': [], 'lspServers': []
}))
""")
    executable.chmod(0o755)
    success_program = executable.read_text()
    command = [str(source / 'bin/agent-harness'), 'runner', 'discover', 'grok',
               '--repo', str(repo), '--expect', 'AGENTS.md', '--executable', str(executable)]
    # The first success call timed out at the 10-second default on macOS CI runners, and
    # a loaded runner is the other possible cause (#594), so this call allows 30.
    result = subprocess.run(command + ['--timeout', '30'], capture_output=True, text=True,
                            env={**os.environ, 'XAI_API_KEY': 'private-sentinel',
                                 'GROK_HOME': '/private-sentinel'})
    assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
    evidence = json.loads(result.stdout)
    observed_at = datetime.strptime(evidence['observedAt'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=timezone.utc)
    assert 0 <= (datetime.now(timezone.utc) - observed_at).total_seconds() < 60
    assert evidence['discovery']['status'] == 'observed'
    assert evidence['discovery']['expectedInstructions'] == [{'index': 1, 'matched': True}]
    assert evidence['nativeVersion'] == '0.1.42'
    assert evidence['isolation']['temporaryHome'] is True
    assert evidence['decisionQualified'] is False and evidence['executionQualified'] is False
    assert 'private' not in result.stdout and str(repo) not in result.stdout
    missing = subprocess.run(command[:-1] + [str(root / 'missing')], capture_output=True, text=True)
    assert missing.returncode != 0
    assert json.loads(missing.stdout)['discovery']['reason'] == 'missing-executable'
    assert not missing.stderr
    executable.write_text('#!/bin/sh\necho private-sentinel >&2\nexit 7\n')
    failed = subprocess.run(command, capture_output=True, text=True)
    assert failed.returncode != 0
    assert json.loads(failed.stdout)['discovery']['reason'] == 'native-failed'
    assert 'private-sentinel' not in failed.stdout + failed.stderr
    for output in ('private-sentinel', '{}', '[]', '{"grokVersion":"private-sentinel"}'):
        executable.write_text('#!/bin/sh\nprintf %s ' + "'" + output + "'\n")
        invalid = subprocess.run(command, capture_output=True, text=True)
        assert invalid.returncode != 0
        assert json.loads(invalid.stdout)['discovery']['reason'] == 'unsupported-output'
        assert 'private-sentinel' not in invalid.stdout + invalid.stderr
    executable.write_text(success_program.replace("'AGENTS.md'", "'OTHER.md'"))
    absent = subprocess.run(command, capture_output=True, text=True)
    assert absent.returncode != 0
    assert json.loads(absent.stdout)['discovery']['reason'] == 'expected-instruction-missing'
    assert json.loads(absent.stdout)['discovery']['expectedInstructions'] == [
        {'index': 1, 'matched': False}]
    executable.write_text('#!/bin/sh\necho private-sentinel >&2\nsleep 8\n')
    started = time.monotonic()
    expired = subprocess.run(command + ['--timeout', '1'], capture_output=True, text=True, timeout=5)
    assert expired.returncode != 0 and time.monotonic() - started < 5
    assert json.loads(expired.stdout)['discovery']['reason'] == 'timeout'
    assert 'private-sentinel' not in expired.stdout + expired.stderr
    def write_report(changes):
        executable.write_text(success_program.replace('print(json.dumps({', 'report = {').replace(
            '}))', '}\n' + changes + '\nprint(json.dumps(report))'))

    for reported_path in ('absent/../AGENTS.md', 'AGENTS.md/../AGENTS.md', 'AGENTS.md/'):
        write_report("report['projectInstructions'][0]['path'] = " + repr(reported_path))
        invalid = subprocess.run(command, capture_output=True, text=True)
        assert invalid.returncode != 0, reported_path
        assert json.loads(invalid.stdout)['discovery']['expectedInstructions'] == [
            {'index': 1, 'matched': False}]
        assert 'private-sentinel' not in invalid.stdout + invalid.stderr
    write_report("report['projectInstructions'][0]['path'] = 'AGENTS.md'")
    relative_report = subprocess.run(command, capture_output=True, text=True)
    assert relative_report.returncode == 0, (relative_report.stdout, relative_report.stderr)

    executable.write_text(success_program.replace('}))', '''}).replace(
    '"projectTrusted": true', '"projectTrusted": false, "projectTrusted": true'))'''))
    ambiguous = subprocess.run(command, capture_output=True, text=True)
    assert ambiguous.returncode != 0
    assert json.loads(ambiguous.stdout)['discovery']['reason'] == 'unsupported-output'
    for field in ('configWarnings', 'mcpConfigProblems'):
        for value in (False, None, 0, {}, 'private-sentinel', [False]):
            write_report('report[' + repr(field) + '] = ' + repr(value))
            invalid = subprocess.run(command, capture_output=True, text=True)
            assert invalid.returncode != 0, (field, value)
            assert json.loads(invalid.stdout)['discovery']['reason'] == 'unsupported-output'
            assert 'private-sentinel' not in invalid.stdout + invalid.stderr
        write_report('report[' + repr(field) + '] = []')
        empty = subprocess.run(command, capture_output=True, text=True)
        assert empty.returncode == 0
        write_report('report[' + repr(field) + "] = [{'message': 'private-sentinel'}]")
        incomplete = subprocess.run(command, capture_output=True, text=True)
        assert incomplete.returncode != 0
        assert json.loads(incomplete.stdout)['discovery']['reason'] == 'native-config-incomplete'
        assert 'private-sentinel' not in incomplete.stdout + incomplete.stderr

    for constant in ('nan', 'inf', '-inf'):
        write_report("report['private-sentinel'] = float(" + repr(constant) + ")")
        invalid = subprocess.run(command, capture_output=True, text=True)
        assert invalid.returncode != 0
        assert json.loads(invalid.stdout)['discovery']['reason'] == 'unsupported-output'
        assert 'private-sentinel' not in invalid.stdout + invalid.stderr

    write_report("report['projectInstructions'].append(dict(report['projectInstructions'][0], vendor='claude'))\n"
                 "report['configSources']['layers'].append({'path': '/private-sentinel/.claude/settings.json', 'role': 'user'})")
    duplicate = subprocess.run(command, capture_output=True, text=True)
    assert duplicate.returncode == 0
    observation = json.loads(duplicate.stdout)['discovery']
    assert observation['duplicateInstructionPaths'] == 1
    assert observation['claudeSourceEntries'] == 2
    assert 'private-sentinel' not in duplicate.stdout + duplicate.stderr
    for changes, reason in (
        ("report['projectTrusted'] = False", 'project-untrusted'),
        ("report['projectInstructions'][0]['disabled'] = True", 'expected-instruction-missing'),
        ("report['configWarnings'] = [{'message': 'private-sentinel'}]", 'native-config-incomplete'),
        ("report['configSources']['layers'] = [{'path': '/private-sentinel', 'role': 'user', 'note': 'parse error'}]",
         'native-config-incomplete'),
    ):
        write_report(changes)
        failed = subprocess.run(command, capture_output=True, text=True)
        assert failed.returncode != 0, changes
        assert json.loads(failed.stdout)['discovery']['reason'] == reason
        assert 'private-sentinel' not in failed.stdout + failed.stderr
    for arguments in (['--expect', '../outside'], ['--expect', str(repo / 'AGENTS.md')],
                      ['--timeout', '0'], ['--timeout', '61']):
        invalid = subprocess.run(command + arguments, capture_output=True, text=True)
        assert invalid.returncode == 2 and not invalid.stdout
    loop = repo / 'private-sentinel-loop'
    loop.symlink_to(loop)
    for arguments in (['--repo', str(loop)], ['--expect', loop.name]):
        invalid = subprocess.run(command + arguments, capture_output=True, text=True)
        assert invalid.returncode == 2 and not invalid.stdout
        assert 'Traceback' not in invalid.stderr and 'private-sentinel' not in invalid.stderr
    executable.write_text(success_program)
    relative = subprocess.run(command[:-1] + ['./fake grok'], cwd=root, capture_output=True, text=True)
    assert relative.returncode == 0, (relative.stdout, relative.stderr)
    (repo / 'private-sentinel-directory').mkdir()
    executable.write_text(success_program.replace("assert 'XAI_API_KEY'",
        "Path('invocation-marker').write_text('called')\nassert 'XAI_API_KEY'"))
    marker = repo / 'invocation-marker'
    for arguments in (['--repo', ''], ['--expect', 'private-sentinel-directory'],
                      ['--expect', 'AGENTS.md/'], ['--repo', 'AGENTS.md/..'],
                      ['--repo', 'AGENTS.md/./..']):
        invalid = subprocess.run(command + arguments, cwd=repo, capture_output=True, text=True)
        assert invalid.returncode == 2 and not invalid.stdout, arguments
        assert not marker.exists(), arguments
        assert 'Traceback' not in invalid.stderr and 'private-sentinel' not in invalid.stderr
    (repo / 'valid-dir').mkdir()
    for directory in ('.', 'valid-dir/..'):
        explicit_current = subprocess.run(command + ['--repo', directory], cwd=repo, capture_output=True, text=True)
        assert explicit_current.returncode == 0 and marker.is_file()
        marker.unlink()
print('runner discovery tests: passed')
PY
