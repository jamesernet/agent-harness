#!/usr/bin/env python3
"""Opt-in, isolated project discovery; never model or execution qualification."""

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import tempfile


def emit(evidence, reason=None):
    if reason:
        evidence['discovery']['reason'] = reason
    print(json.dumps(evidence, indent=2))
    return 1 if reason else 0


def reject_constant(_value):
    raise ValueError('non-JSON numeric constant')


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('duplicate JSON key')
        result[key] = value
    return result


def supported(report, repo):
    """Observed upstream shape, not a promise of native schema stability."""
    # xai-org/grok-build 2bdd1d6, crates/codegen/xai-grok-shell/src/inspect/mod.rs
    if not isinstance(report, dict):
        return False
    if not isinstance(report.get('grokVersion'), str) or not re.fullmatch(
        r'[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.-]+)?', report['grokVersion']
    ):
        return False
    if report.get('cwd') != str(repo) or type(report.get('projectTrusted')) is not bool:
        return False
    for key in ('projectInstructions', 'hooks', 'skills', 'agents', 'plugins',
                'marketplaces', 'mcpServers', 'lspServers'):
        if not isinstance(report.get(key), list) or any(
            not isinstance(item, dict) for item in report[key]
        ):
            return False
    for item in report['projectInstructions']:
        if not all(isinstance(item.get(key), str) and item[key]
                   for key in ('path', 'scope', 'fileType')):
            return False
        if any(type(item.get(key)) is not int or item[key] < 0
               for key in ('sizeBytes', 'approxTokens')):
            return False
        if type(item.get('disabled', False)) is not bool:
            return False
    for key in ('configWarnings', 'mcpConfigProblems'):
        if key in report and (not isinstance(report[key], list) or any(
            not isinstance(item, dict) for item in report[key]
        )):
            return False
    sources = report.get('configSources')
    if not isinstance(sources, dict) or not isinstance(sources.get('layers'), list):
        return False
    return all(isinstance(item, dict) and isinstance(item.get('path'), str)
               and isinstance(item.get('role'), str) for item in sources['layers'])


def claude_source(entry, depth=0):
    if depth > 20:
        return False
    if isinstance(entry, list):
        return any(claude_source(item, depth + 1) for item in entry)
    if not isinstance(entry, dict):
        return False
    for key, value in entry.items():
        if key == 'vendor' and value == 'claude':
            return True
        if key == 'path' and isinstance(value, str) and any(
            part.lower() in ('.claude', 'claude.md', '.claude.json')
            for part in Path(value).parts
        ):
            return True
        if isinstance(value, (dict, list)) and claude_source(value, depth + 1):
            return True
    return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repo', required=True)
    parser.add_argument('--expect', action='append', required=True)
    parser.add_argument('--executable', default='grok')
    parser.add_argument('--timeout', type=int, default=10, metavar='SECONDS')
    args = parser.parse_args()
    if not args.repo:
        parser.error('name an existing disposable repository')
    try:
        if not stat.S_ISDIR(os.stat(args.repo).st_mode):
            parser.error('name an existing disposable repository')
        repo = Path(args.repo).resolve(strict=True)
        original_expected = [os.path.join(str(repo), path) for path in args.expect]
        if not all(stat.S_ISREG(os.stat(path).st_mode) for path in original_expected):
            parser.error('expected instruction paths must name regular files')
        expected = [Path(path).resolve(strict=True) for path in original_expected]
    except (OSError, ValueError, RuntimeError):
        parser.error('use readable paths inside an existing disposable repository')
    if not 1 <= args.timeout <= 60:
        parser.error('timeout must be between 1 and 60 seconds')
    if not repo.is_dir() or any(
        Path(path).is_absolute() or target == repo or repo not in target.parents
        for path, target in zip(args.expect, expected)
    ):
        parser.error('use an existing disposable repository and expected paths inside it')
    evidence = {
        'schemaVersion': 1, 'runner': 'grok', 'nativeVersion': None,
        'observedAt': datetime.now(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z'),
        'sourceRevision': None,
        'isolation': {'temporaryHome': True, 'allowlistedEnvironment': True},
        'discovery': {'status': 'failed', 'expectedInstructions': []},
        'decisionQualified': False, 'executionQualified': False,
    }
    try:
        revision = subprocess.run(
            ['git', '-C', str(Path(__file__).resolve().parent.parent), 'rev-parse', 'HEAD'],
            capture_output=True, text=True, check=False, timeout=2,
            env={'PATH': os.defpath, 'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': os.devnull},
        )
        if revision.returncode == 0 and re.fullmatch(r'[0-9a-f]{40,64}\n?', revision.stdout):
            evidence['sourceRevision'] = revision.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    executable = shutil.which(args.executable)
    if executable is None:
        return emit(evidence, 'missing-executable')
    executable = str(Path(executable).resolve())
    with tempfile.TemporaryDirectory(prefix='harness-grok-discovery.') as home:
        environment = {'HOME': home, 'PATH': os.defpath, 'LANG': 'C', 'LC_ALL': 'C',
                       'XDG_CONFIG_HOME': home, 'XDG_CACHE_HOME': home,
                       'XDG_DATA_HOME': home, 'XDG_STATE_HOME': home,
                       'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': os.devnull}
        with tempfile.TemporaryFile() as output:
            try:
                process = subprocess.Popen([executable, 'inspect', '--json'], cwd=repo,
                                           env=environment, stdout=output, stderr=subprocess.DEVNULL,
                                           stdin=subprocess.DEVNULL, start_new_session=True)
            except OSError:
                return emit(evidence, 'native-unavailable')
            try:
                process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
                return emit(evidence, 'timeout')
            output.seek(0)
            raw = output.read(1024 * 1024 + 1)
    if process.returncode != 0:
        return emit(evidence, 'native-failed')
    if len(raw) > 1024 * 1024:
        return emit(evidence, 'unsupported-output')
    try:
        report = json.loads(raw, parse_constant=reject_constant, object_pairs_hook=unique_object)
    except (ValueError, RecursionError):
        return emit(evidence, 'unsupported-output')
    if not supported(report, repo):
        return emit(evidence, 'unsupported-output')
    evidence['nativeVersion'] = report['grokVersion']
    if not report['projectTrusted']:
        return emit(evidence, 'project-untrusted')
    if report.get('configWarnings') or report.get('mcpConfigProblems') or any(
        item.get('note') not in (None, 'empty') for item in report['configSources']['layers']
    ):
        return emit(evidence, 'native-config-incomplete')
    try:
        paths = []
        for item in report['projectInstructions']:
            if item.get('disabled', False):
                continue
            original = os.path.join(str(repo), item['path'])
            try:
                regular = stat.S_ISREG(os.stat(original).st_mode)
            except (FileNotFoundError, NotADirectoryError):
                continue
            if regular:
                paths.append(Path(original).resolve(strict=True))
    except (OSError, ValueError, RuntimeError):
        return emit(evidence, 'unsupported-output')
    evidence['discovery'] = {
        'status': 'observed', 'instructionCount': len(paths),
        'duplicateInstructionPaths': len(paths) - len(set(paths)),
        'claudeSourceEntries': sum(claude_source(item) for key, entries in report.items()
                                   if isinstance(entries, list) for item in entries)
        + sum(claude_source(item) for item in report['configSources']['layers']),
        'expectedInstructions': [{'index': index, 'matched': path in paths and path.is_file()}
                                 for index, path in enumerate(expected, 1)],
    }
    if not all(item['matched'] for item in evidence['discovery']['expectedInstructions']):
        evidence['discovery']['status'] = 'failed'
        return emit(evidence, 'expected-instruction-missing')
    return emit(evidence)


if __name__ == '__main__':
    raise SystemExit(main())
