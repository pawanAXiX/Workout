import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("quality_runner", ROOT / "scripts/quality/run_simulator.py")
runner = importlib.util.module_from_spec(spec); spec.loader.exec_module(runner)


class RunnerTests(unittest.TestCase):
    def test_full_matrix_has_every_requested_dimension(self):
        matrix = runner.profiles(True)
        self.assertEqual(len(matrix), 48)
        for key, values in {"device": {"small", "large", "ipad"}, "appearance": {"light", "dark"}, "text": {"default", "accessibility5"}, "contrast": {"standard", "increased"}, "transparency": {"normal", "reduced"}}.items():
            self.assertEqual({row[key] for row in matrix}, values)

    def test_inventory_covers_all_registered_screens_and_six_fixtures(self):
        inv = runner.inventory()
        self.assertTrue(set(inv["registeredScreens"]).issubset({x["screen"] for x in inv["cases"]}))
        self.assertEqual(len({x["id"] for x in inv["cases"]}), len(inv["cases"]))
        self.assertEqual({x["fixture"] for x in inv["cases"]}, {"fresh", "typical", "active-workout", "three-years", "long-names", "failing-network"})

    def test_affected_selection_rejects_unknown_cases(self):
        cases = runner.inventory()["cases"]
        with self.assertRaises(ValueError): runner.select_cases(cases, "typo", True)
        selected = runner.select_cases(cases, "foodPhoto", False)
        self.assertTrue(selected and all(x["screen"] == "foodPhoto" for x in selected))

    def test_smoke_does_not_pretend_to_be_full_matrix(self):
        self.assertEqual(len(runner.profiles(False)), 1)
        self.assertEqual(len(runner.select_cases(runner.inventory()["cases"], None, False)), 5)

    def test_patch_v2_test_run_keeps_original_and_passes_explicit_settings(self):
        original = {"TestConfigurations": [{"TestTargets": [{"TestBundlePath": "__TESTROOT__/UITests.xctest", "EnvironmentVariables": {"KEEP": "value"}}]}]}
        result = runner.patch_test_run(original, {"appearance": "dark"}, ["screen-today"])
        env = result["TestConfigurations"][0]["TestTargets"][0]["EnvironmentVariables"]
        self.assertEqual(env["KEEP"], "value")
        self.assertEqual(env["QUALITY_CASE_IDS"], "screen-today")
        self.assertNotIn("QUALITY_CASE_IDS", original["TestConfigurations"][0]["TestTargets"][0]["EnvironmentVariables"])

    def test_patch_v1_test_run_and_reject_unrecognized_format(self):
        result = runner.patch_test_run({"UITests": {"TestBundlePath": "test"}}, {}, ["x"])
        self.assertEqual(result["UITests"]["EnvironmentVariables"]["QUALITY_CASE_IDS"], "x")
        with self.assertRaises(ValueError): runner.patch_test_run({"unknown": []}, {}, [])

    def test_project_has_isolated_identity_and_existing_test_sources(self):
        with tempfile.TemporaryDirectory() as temporary:
            project = runner.project_spec(ROOT, Path(temporary), Path(temporary) / "QualityInventory.json")
        app = project["targets"][runner.SCHEME]
        self.assertEqual(app["settings"]["PRODUCT_BUNDLE_IDENTIFIER"], "com.myworkout.traininglog.quality")
        self.assertNotIn("WORKOUT_NATIVE", str(project))
        self.assertIn("WorkoutCoreTests", project["targets"])
        self.assertIn("WorkoutUITests", project["targets"])
        self.assertEqual(project["configs"], {"Debug": "debug"})
        self.assertFalse(app["info"]["properties"]["WorkoutNativeServices"])

    def test_no_personal_simulator_erase_or_git_or_download_commands(self):
        source = (ROOT / "scripts/quality/run_simulator.py").read_text()
        self.assertNotIn('"erase"', source)
        self.assertNotIn('"git"', source)
        self.assertNotIn('"curl"', source)
        self.assertIn('for device in created.values()', source)


if __name__ == "__main__": unittest.main()
