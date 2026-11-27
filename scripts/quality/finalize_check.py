#!/usr/bin/env python3
"""Validate a check.sh run and retain the separately identified owner test IPA."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
from check_code import check_log, scan_sources
from verify_release import verify


def finalize(root, evidence, round_name, build_number):
    errors = scan_sources(root); host_warnings = []
    logs = [('swift-tests.log', 'tests'), ('test-build.log', 'build'), ('release-build.log', 'build')]
    for name, kind in logs:
        found, notes = check_log(evidence / name, kind)
        errors.extend(found); host_warnings.extend(notes)
    python_log = (evidence / 'python-tests.log').read_text()
    if '\nOK\n' not in python_log or 'FAILED' in python_log: errors.append('Python quality-tool tests did not pass')
    hints = json.loads((evidence / 'source-hints.json').read_text())
    if not hints['contrastPassed']: errors.append('Opaque text-token contrast failed')
    test_path = root / '.build/iphone-test-source/xtool/MyWorkout.ipa'
    test = verify(test_path, test_app=True)
    production = verify(root / 'xtool/MyWorkout.ipa')
    if test['build'] != str(build_number): errors.append('Test build number mismatch')
    result = {'passed': not errors, 'failures': errors, 'knownHostToolWarningLocations': host_warnings,
              'test': test, 'production': production, 'sourceHints': len(hints['sourceHints']),
              'logs': {name: hashlib.sha256((evidence / name).read_bytes()).hexdigest() for name, _ in logs},
              'round': round_name, 'ownerStatus': 'NOT RUN', 'uiStatus': 'built, not verified',
              'productionDefinitionOfDone': 'not met'}
    if not errors:
        destination = root / 'dist' / f'MyWorkout-Test-{round_name}-b{build_number}.ipa'
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(test_path, destination)
        if hashlib.sha256(destination.read_bytes()).hexdigest() != test['ipaSHA256']: raise ValueError('Retained test IPA copy differs')
        result['test']['path'] = str(destination)
        round_folder = root / 'docs/quality/rounds' / round_name
        (round_folder / 'screenshots').mkdir(parents=True, exist_ok=True)
        (round_folder / 'ARTIFACT.json').write_text(json.dumps(result, indent=2) + '\n')
        (root / 'docs/quality/LATEST-CHECK.txt').write_text(str(evidence) + '\n')
    (evidence / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--evidence', type=Path, required=True)
    parser.add_argument('--round', required=True)
    parser.add_argument('--build', required=True)
    args = parser.parse_args()
    result = finalize(args.root, args.evidence, args.round, args.build)
    print(json.dumps({'passed': result['passed'], 'failures': result['failures'], 'testIPA': result['test']['path'],
                      'testSHA256': result['test']['ipaSHA256'], 'ownerStatus': result['ownerStatus']}, indent=2))
    raise SystemExit(0 if result['passed'] else 1)


if __name__ == '__main__': main()
