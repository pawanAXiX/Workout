import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest

SCRIPT_DIR = Path(__file__).resolve().parents[2] / 'scripts' / 'quality'
sys.path.insert(0, str(SCRIPT_DIR))
spec = importlib.util.spec_from_file_location('check_code', SCRIPT_DIR / 'check_code.py')
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class CodeGateTests(unittest.TestCase):
    def check_text(self, text, kind='tests'):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'log.txt'; path.write_text(text)
            return gate.check_log(path, kind)

    def test_successful_test_completion_required(self):
        self.assertTrue(self.check_text('Build complete!')[0])
        self.assertFalse(self.check_text('✔ Test run with 192 tests in 0 suites passed after 1 second.')[0])

    def test_failures_cannot_hide_behind_a_later_success(self):
        self.assertTrue(self.check_text('✘ Test bad failed\n✔ Test run with 1 tests in 0 suites passed')[0])

    def test_source_and_unknown_warnings_fail(self):
        self.assertTrue(self.check_text('/tmp/A.swift:2:3: warning: unsafe\n✔ Test run with 1 tests passed')[0])
        self.assertTrue(self.check_text('warning: something unexpected\n✔ Test run with 1 tests passed')[0])

    def test_known_tool_warning_is_recorded_not_hidden(self):
        errors, notes = self.check_text("warning: '--build-system native' has been deprecated\n✔ Test run with 1 tests passed")
        self.assertFalse(errors); self.assertEqual(len(notes), 1)

    def test_ipa_packaging_completion_required(self):
        self.assertTrue(self.check_text('Build complete!', 'build')[0])
        self.assertFalse(self.check_text('Build complete!\nWrote to /tmp/Test.ipa', 'build')[0])

    def test_secret_match_reports_location_without_value(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); (root / 'Sources').mkdir()
            token = 'sk-' + 'A' * 40
            (root / 'Sources' / 'Bad.swift').write_text('let value = "' + token + '"')
            errors = gate.scan_sources(root)
            self.assertEqual(len(errors), 1)
            self.assertNotIn(token, str(errors))
            self.assertIn('Bad.swift:1', errors[0])
