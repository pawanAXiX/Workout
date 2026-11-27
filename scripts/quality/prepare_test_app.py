#!/usr/bin/env python3
"""Prepare an isolated xtool source copy; never edit production configuration."""
import argparse
import json
from pathlib import Path
import plistlib
import shutil

TEST_BUNDLE = 'com.myworkout.traininglog.test'


def prepare(root, destination, build_number='53'):
    root, destination = root.resolve(), destination.resolve()
    expected = root / '.build' / 'iphone-test-source'
    if destination != expected:
        raise ValueError('Test source destination must be the dedicated .build/iphone-test-source directory')
    destination.mkdir(parents=True, exist_ok=True)
    for directory in ['Sources', 'Resources', 'Tests']:
        target = destination / directory
        if target.is_symlink(): raise ValueError('Refusing a symlinked test source directory')
        if target.exists(): shutil.rmtree(target)
        shutil.copytree(root / directory, target, ignore=shutil.ignore_patterns('__pycache__'))
    shutil.copy2(root / 'Package.swift', destination / 'Package.swift')
    info = plistlib.loads((root / 'Resources/Info.plist').read_bytes())
    info.update(CFBundleDisplayName='My Workout Test', CFBundleVersion=str(build_number), WorkoutNativeServices=False)
    info['CFBundleURLTypes'] = [{'CFBundleURLName': TEST_BUNDLE, 'CFBundleURLSchemes': ['myworkout-test']}]
    (destination / 'Resources/Info.plist').write_bytes(plistlib.dumps(info))
    (destination / 'xtool.yml').write_text('version: 1\nproduct: MyWorkout\nbundleID: ' + TEST_BUNDLE + '\ninfoPath: Resources/Info.plist\niconPath: Resources/AppIcon.png\n')
    return {'source': str(destination), 'bundleID': TEST_BUNDLE, 'displayName': 'My Workout Test',
            'configuration': 'debug', 'requiredEnvironment': {'MYWORKOUT_TEST_BUILD': '1'}, 'build': str(build_number)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--build-number', default='53')
    args = parser.parse_args()
    print(json.dumps(prepare(args.root, args.root / '.build/iphone-test-source', args.build_number), indent=2))


if __name__ == '__main__': main()
