#!/usr/bin/env python3
"""Local code-level gate; never claims simulator, visual or device verification."""
import argparse
import hashlib
import json
from pathlib import Path
import re
from verify_release import verify

# High-confidence token formats only. This is a scoped static check, not proof
# that all possible secrets are absent. Report locations without matched values.
SECRET_PATTERNS = [
    re.compile(r"sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{32,}"),
    re.compile(r"\bAKIA[A-Z0-9]{16}\b"),
    re.compile(r"\bgh[pousr]_[A-Za-z0-9]{36,}\b"),
    re.compile(r"\bgithub_pat_[A-Za-z0-9_]{60,}\b"),
    re.compile(r"-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----"),
]
TOOL_WARNINGS = [
    re.compile(r"^warning: '--build-system native' has been deprecated"),
    re.compile(r"^warning: /.*(?:\.swiftpm|\.cache/org\.swift\.swiftpm)(?:/(?:configuration|security))? is not accessible or not writable, disabling user-level cache features\.$"),
    re.compile(r"^warning: '[^']+': failed (?:loading|storing) (?:cached manifest|manifest .* in cache).*unable to open database file"),
]


def check_log(path, kind):
    text = path.read_text()
    errors, environmental = [], []
    for number, line in enumerate(text.splitlines(), 1):
        if 'warning:' in line:
            warning = line[line.index('warning:'):]
            if any(pattern.search(warning) for pattern in TOOL_WARNINGS): environmental.append(f'{path}:{number}')
            else: errors.append(f'{path}:{number}: unclassified warning')
        if re.search(r'(^|\s)(?:error:|✘)', line): errors.append(f'{path}:{number}: failure diagnostic')
    if kind == 'tests':
        matches = re.findall(r'Test run with (\d+) tests[^\n]* passed', text)
        if not matches: errors.append(f'{path}: missing successful Swift Testing completion')
    else:
        if 'Build complete!' not in text or not re.search(r'Wrote to .*\.ipa', text):
            errors.append(f'{path}: missing successful IPA build completion')
    return errors, environmental


def scan_sources(root):
    problems = []
    extensions = {'.swift', '.py', '.sh', '.json', '.plist', '.xcprivacy', '.yaml', '.yml'}
    paths = [root / 'Package.swift', root / 'Info.plist', root / 'project.yml']
    for directory in ['Sources', 'Tests', 'scripts', 'Resources']:
        paths.extend((root / directory).rglob('*'))
    for path in paths:
        if not path.is_file() or path.suffix not in extensions: continue
        if path.is_symlink():
            problems.append(f'{path}: source symlink requires explicit inspection'); continue
        for number, line in enumerate(path.read_text(errors='replace').splitlines(), 1):
            if any(pattern.search(line) for pattern in SECRET_PATTERNS):
                problems.append(f'{path}:{number}: possible embedded secret (value withheld)')
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--test-log', type=Path, required=True)
    parser.add_argument('--build-log', type=Path, required=True)
    parser.add_argument('--ipa', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    errors = scan_sources(args.root)
    if not (args.root / 'Package.swift').is_file() or not (args.root / 'Sources').is_dir():
        errors.append('Source root must contain Package.swift and Sources')
    notes = []
    for kind, path in [('tests', args.test_log), ('build', args.build_log)]:
        found, environmental = check_log(path, kind)
        errors.extend(found); notes.extend(environmental)
    release = None
    try: release = verify(args.ipa)
    except Exception as failure: errors.append('IPA integrity check failed: ' + type(failure).__name__)
    report = {'passed': not errors, 'failures': errors, 'knownHostToolWarningLocations': notes,
              'logs': {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in [args.test_log, args.build_log]},
              'secretScanScope': 'Sources, Tests, scripts, Resources and package/native manifests; high-confidence formats only',
              'release': release, 'visualChecks': 'not run; owner authorized code-level work',
              'productionDefinitionOfDone': 'not met'}
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({'passed': not errors, 'failures': errors, 'report': str(args.output)}, indent=2))
    raise SystemExit(1 if errors else 0)


if __name__ == '__main__': main()
