import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

def module(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts/quality' / (name + '.py'))
    result = importlib.util.module_from_spec(spec); spec.loader.exec_module(result)
    return result

prepare = module('prepare_test_app')
hints = module('source_hints')


class IPhoneLoopTests(unittest.TestCase):
    def test_contrast_matches_black_white_and_equal_colors(self):
        self.assertAlmostEqual(hints.contrast(0, 0xffffff), 21)
        self.assertAlmostEqual(hints.contrast(0x224466, 0x224466), 1)

    def test_current_tokens_have_required_opaque_text_pairs(self):
        report = hints.inspect(ROOT)
        self.assertTrue(report['contrastPassed'])
        self.assertEqual(len(report['opaqueTextTokenPairs']), 60)
        self.assertFalse(report['hintsAreFailures'])
        self.assertTrue(any(hint['kind'] == 'hard-coded-user-text' for hint in report['sourceHints']))

    def test_test_source_preparation_never_mutates_production_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ['Sources', 'Resources', 'Tests']: (root / name).mkdir()
            original = plistlib.dumps({'CFBundleDisplayName': 'My Workout', 'CFBundleVersion': '52'})
            (root / 'Resources/Info.plist').write_bytes(original)
            (root / 'Package.swift').write_text('// test fixture')
            (root / 'xtool.yml').write_text('bundleID: com.myworkout.traininglog\n')
            target = root / '.build/iphone-test-source'
            metadata = prepare.prepare(root, target, '53')
            self.assertEqual((root / 'Resources/Info.plist').read_bytes(), original)
            self.assertEqual((root / 'xtool.yml').read_text(), 'bundleID: com.myworkout.traininglog\n')
            info = plistlib.loads((target / 'Resources/Info.plist').read_bytes())
            self.assertEqual(info['CFBundleDisplayName'], 'My Workout Test')
            self.assertEqual(info['CFBundleVersion'], '53')
            self.assertFalse(info['WorkoutNativeServices'])
            self.assertEqual(metadata['bundleID'], 'com.myworkout.traininglog.test')
            self.assertEqual(info['CFBundleURLTypes'][0]['CFBundleURLSchemes'], ['myworkout-test'])

    def test_preparation_refuses_any_other_destination(self):
        with self.assertRaises(ValueError): prepare.prepare(ROOT, ROOT / 'Sources')

class EvaluatedManifestTests(unittest.TestCase):
    def manifest(self, enabled):
        import json
        import os
        import subprocess
        env = dict(os.environ, MYWORKOUT_TEST_BUILD='1' if enabled else '0')
        result = subprocess.run(['swift', 'package', 'dump-package'], cwd=ROOT, env=env,
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
        return json.loads(result.stdout)

    def test_isolation_flag_reaches_app_core_and_system_only_in_debug(self):
        manifest = self.manifest(True)
        seen = set()
        for target in manifest['targets']:
            for setting in target.get('settings', []):
                if setting.get('kind', {}).get('define', {}).get('_0') == 'WORKOUT_TEST':
                    self.assertEqual(setting.get('condition', {}).get('config'), 'debug')
                    seen.add(target['name'])
        self.assertEqual(seen, {'WorkoutCore', 'WorkoutSystem', 'MyWorkout'})

    def test_normal_build_does_not_define_test_condition(self):
        manifest = self.manifest(False)
        for target in manifest['targets']:
            for setting in target.get('settings', []):
                self.assertNotEqual(setting.get('kind', {}).get('define', {}).get('_0'), 'WORKOUT_TEST')
