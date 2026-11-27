#!/usr/bin/env python3
"""Prepare/run Phase 0 locally. No Git, downloads, accounts, or personal simulators."""
from __future__ import annotations
import argparse
import copy
import datetime as dt
import itertools
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.myworkout.traininglog.quality"
SCHEME = "MyWorkoutQuality"


def inventory(root=ROOT):
    text = (root / "Sources/WorkoutCore/CoachActions.swift").read_text()
    body = text.split("package enum CoachScreen:", 1)[1].split("\n}", 1)[0]
    screens = []
    for line in body.splitlines():
        if line.strip().startswith("case "):
            screens.extend(x.strip().split("=")[0].strip() for x in line.strip()[5:].split(","))
    active = {"workout", "finishWorkout", "swapExercise", "superset", "sessionEquipment", "addExercise", "exerciseDetails", "exerciseMuscles", "workoutDefaults"}
    cases = [{"id": "screen-" + name, "screen": name, "fixture": "active-workout" if name in active else "typical"} for name in screens]
    roots = ["today", "cycle", "history", "insights", "coach"]
    for fixture in ["fresh", "active-workout", "three-years", "long-names", "failing-network"]:
        for screen in roots:
            cases.append({"id": fixture + "-" + screen, "screen": screen, "fixture": fixture})
    extras = {
        "logger": "active-workout", "restTimer": "active-workout", "workoutSummary": "typical",
        "coachConsent": "typical", "coachActionReview": "typical", "providerNew": "typical",
        "equipmentEditor": "typical", "nutrientEditor": "typical", "libraryEditor": "typical",
        "historicalExercise": "typical", "historicalSet": "typical", "historicalSetAdd": "typical", "historicalExerciseAdd": "typical",
    }
    cases.extend({"id": "flow-" + screen, "screen": screen, "fixture": fixture} for screen, fixture in extras.items())
    insight_body = (root / "Sources/WorkoutCore/CoachInsights.swift").read_text().split("package enum CoachInsight:", 1)[1].split("\n", 3)[0:3]
    for line in insight_body:
        if line.strip().startswith("case "):
            for name in line.strip()[5:].split(","):
                cases.append({"id": "insight-" + name.strip(), "screen": "insight." + name.strip(), "fixture": "typical"})
    return {"schemaVersion": 1, "registeredScreens": screens, "cases": cases,
            "scope": "Prepared coverage, not evidence of visits. Prerequisite failures must fail tests and be recorded.",
            "knownOwnerPrerequisites": ["googleRestore", "iCloudBackup", "iCloudRestore"],
            "viewportLimit": 4}


def profiles(full):
    if not full:
        return [{"device": "small", "appearance": "light", "text": "default", "contrast": "standard", "transparency": "normal"}]
    return [dict(zip(["device", "appearance", "text", "contrast", "transparency"], values))
            for values in itertools.product(["small", "large", "ipad"], ["light", "dark"], ["default", "accessibility5"], ["standard", "increased"], ["normal", "reduced"])]


def project_spec(root, build, inventory_path):
    def source(path): return str(root / path)
    settings = {"SWIFT_VERSION": "6.0", "SWIFT_INCLUDE_PATHS": ["$(inherited)", source("Sources/CSQLite")],
                "OTHER_SWIFT_FLAGS": "$(inherited) -package-name MyWorkout", "SWIFT_STRICT_CONCURRENCY": "complete",
                "SWIFT_TREAT_WARNINGS_AS_ERRORS": "YES", "CODE_SIGNING_ALLOWED": "NO", "GENERATE_INFOPLIST_FILE": "YES",
                "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG", "IPHONEOS_DEPLOYMENT_TARGET": "17.0"}
    targets = {}
    for name in ["WorkoutCore", "WorkoutStorage", "WorkoutSystem"]:
        targets[name] = {"type": "framework" if name == "WorkoutSystem" else "framework.static", "platform": "iOS",
                         "sources": [source("Sources/" + name)], "settings": {"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + "." + name, "SKIP_INSTALL": "YES"}}
    targets["WorkoutStorage"]["dependencies"] = [{"sdk": "libsqlite3.tbd"}]
    targets[SCHEME] = {"type": "application", "platform": "iOS",
        "sources": [source("Sources/MyWorkout"), source("Native/Assets.xcassets"), source("Native/PrivacyInfo.xcprivacy")],
        "dependencies": [{"target": "WorkoutCore", "embed": False}, {"target": "WorkoutStorage", "embed": False}, {"target": "WorkoutSystem", "embed": True}],
        "settings": {"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID, "TARGETED_DEVICE_FAMILY": "1,2", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon"},
        "info": {"path": str(build / "Info.plist"), "properties": {"CFBundleDisplayName": "My Workout QA", "CFBundleShortVersionString": "3.4.1", "CFBundleVersion": "52",
            "UILaunchScreen": {}, "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
            "UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
            "NSCameraUsageDescription": "Capture a synthetic test photo for local QA.", "WorkoutNativeServices": False}}}
    targets["WorkoutCoreTests"] = {"type": "bundle.unit-test", "platform": "iOS",
        "sources": [source("Tests/WorkoutCoreTests"), {"path": source("Tests/Fixtures"), "type": "folder", "buildPhase": "resources"}],
        "dependencies": [{"target": "WorkoutCore"}, {"target": "WorkoutStorage"}, {"sdk": "libsqlite3.tbd"}]}
    targets["WorkoutUITests"] = {"type": "bundle.ui-testing", "platform": "iOS",
        "sources": [source("Tests/WorkoutUITests"), {"path": str(inventory_path), "buildPhase": "resources"}],
        "dependencies": [{"target": SCHEME}], "settings": {"TEST_TARGET_NAME": SCHEME, "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".uitests"}}
    return {"name": SCHEME, "configs": {"Debug": "debug"}, "options": {"deploymentTarget": {"iOS": "17.0"}}, "settings": {"base": settings}, "targets": targets,
        "schemes": {SCHEME: {"build": {"targets": {SCHEME: "all", "WorkoutCoreTests": "test", "WorkoutUITests": "test"}},
            "test": {"config": "Debug", "targets": [{"name": "WorkoutCoreTests", "parallelizable": False}, {"name": "WorkoutUITests", "parallelizable": False}]}}}}


def patch_test_run(data, profile, case_ids):
    result = copy.deepcopy(data)
    count = 0
    def visit(node):
        nonlocal count
        if isinstance(node, dict):
            if "TestBundlePath" in node:
                env = node.setdefault("EnvironmentVariables", {})
                env["QUALITY_PROFILE_JSON"] = json.dumps(profile, sort_keys=True)
                env["QUALITY_CASE_IDS"] = ",".join(case_ids)
                count += 1
            for value in list(node.values()): visit(value)
        elif isinstance(node, list):
            for value in node: visit(value)
    visit(result)
    if not count: raise ValueError("Unrecognized .xctestrun structure; no test environment was patched.")
    return result


def run_command(args, log, check=True):
    with log.open("a") as stream:
        stream.write(json.dumps(args) + "\n"); stream.flush()
        result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT)
    if check and result.returncode: raise RuntimeError(f"Command failed ({result.returncode}); read {log}")
    return result.returncode


def capture_json(args):
    return json.loads(subprocess.check_output(args, text=True))


def select_cases(all_cases, requested, full):
    if requested:
        names = set(requested.split(","))
        selected = [case for case in all_cases if case["id"] in names or case["screen"] in names]
        recognized = {case["id"] for case in selected} | {case["screen"] for case in selected}
        if names - recognized: raise ValueError("Unknown requested screens/cases: " + ", ".join(sorted(names - recognized)))
        return selected
    if full: return all_cases
    return [case for case in all_cases if case["id"] in {"screen-today", "screen-workout", "screen-history", "screen-insights", "screen-coach"}]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", action="store_true", help="Execute on macOS; default only writes a plan/spec.")
    parser.add_argument("--full", action="store_true", help="All inventory cases × all 48 matrix profiles.")
    parser.add_argument("--cases", help="Comma-separated case IDs or screen names for affected-screen iterations.")
    parser.add_argument("--runtime", help="Installed iOS simulator runtime identifier.")
    parser.add_argument("--small-device-type"); parser.add_argument("--large-device-type"); parser.add_argument("--ipad-device-type")
    parser.add_argument("--list-devices", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args(argv)
    if args.list_devices:
        if platform.system() != "Darwin": parser.error("Simulator device inventory requires macOS with Xcode.")
        for kind in ["runtimes", "devicetypes"]:
            subprocess.run(["xcrun", "simctl", "list", kind, "--json"], check=True)
        return 0
    inv = inventory(); cases = select_cases(inv["cases"], args.cases, args.full)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    output = (args.output or ROOT / "docs/quality/evidence/simulator" / stamp).resolve()
    output.mkdir(parents=True, exist_ok=True)
    build = (ROOT / ".build/quality-simulator").resolve(); build.mkdir(parents=True, exist_ok=True)
    inventory_path = build / "QualityInventory.json"; inventory_path.write_text(json.dumps(inv, indent=2) + "\n")
    spec_path = build / "project.json"; spec_path.write_text(json.dumps(project_spec(ROOT, build, inventory_path), indent=2) + "\n")
    matrix = profiles(args.full)
    plan = {"mode": "full" if args.full and not args.cases else "affected" if args.cases else "smoke", "profiles": matrix, "cases": cases,
            "plannedLaunches": len(matrix) * len(cases), "executed": False, "screenshotsReviewed": False,
            "requires": ["macOS", "compatible Xcode/iOS Simulator SDK", "preinstalled XcodeGen", "explicit supported runtime/device type IDs"],
            "privacy": "Separate QA bundle, synthetic data, in-memory SQLite, HTTP stubs; no Git or personal simulator erasure."}
    (output / "plan.json").write_text(json.dumps(plan, indent=2) + "\n")
    print(f"Prepared {len(cases)} cases across {len(matrix)} profiles ({plan['plannedLaunches']} launches). Not executed.")
    if not args.run: return 0
    if platform.system() != "Darwin": parser.error("Execution blocked: this is not macOS. The generated plan is not simulator evidence.")
    for tool in ["xcodebuild", "xcrun", "xcodegen"]:
        if not shutil.which(tool): parser.error(f"Missing existing developer tool: {tool}. Nothing is installed automatically.")
    device_types = {"small": args.small_device_type, "large": args.large_device_type, "ipad": args.ipad_device_type}
    required = {p["device"] for p in matrix}
    if not args.runtime or any(not device_types[k] for k in required): parser.error("Supply --runtime and required --*-device-type identifiers from --list-devices.")
    if len({device_types[k] for k in required}) != len(required): parser.error("Matrix roles must use distinct device types.")
    available = capture_json(["xcrun", "simctl", "list", "--json"])
    runtime = next((x for x in available["runtimes"] if x["identifier"] == args.runtime and x.get("isAvailable")), None)
    known_types = {x["identifier"] for x in available["devicetypes"]}
    if not runtime or any(device_types[k] not in known_types for k in required): parser.error("Requested runtime/device types are not installed and available.")
    log = output / "runner.log"; created = {}; results = []
    summary = {"executed": True, "phase0Passed": False, "screenshotsReviewed": False, "runtime": runtime, "deviceTypes": {key: device_types[key] for key in required}, "profiles": results}
    try:
        run_command(["xcodegen", "generate", "--spec", str(spec_path), "--project", str(build)], log)
        project = build / (SCHEME + ".xcodeproj")
        derived = build / "DerivedData"
        run_command(["xcodebuild", "build-for-testing", "-project", str(project), "-scheme", SCHEME, "-configuration", "Debug", "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(derived), "CODE_SIGNING_ALLOWED=NO"], log)
        originals = list((derived / "Build/Products").glob("*.xctestrun"))
        if len(originals) != 1: raise RuntimeError("Expected exactly one generated .xctestrun file.")
        original = originals[0]; run_data = plistlib.loads(original.read_bytes())
        for number, profile in enumerate(matrix):
            role = profile["device"]
            if role not in created:
                identifier = subprocess.check_output(["xcrun", "simctl", "create", "MyWorkout-QA-" + uuid.uuid4().hex[:10], device_types[role], args.runtime], text=True).strip()
                uuid.UUID(identifier)  # Validate before any cleanup command can use it.
                created[role] = identifier
                run_command(["xcrun", "simctl", "boot", identifier], log)
                run_command(["xcrun", "simctl", "bootstatus", identifier, "-b"], log)
            device = created[role]
            record = {"profile": profile, "status": "started"}; results.append(record)
            run_dir = output / f"{number:02d}-{role}-{profile['appearance']}-{profile['text']}-{profile['contrast']}-{profile['transparency']}"
            run_dir.mkdir()
            setup = [
                ["xcrun", "simctl", "ui", device, "appearance", profile["appearance"]],
                ["xcrun", "simctl", "ui", device, "increase_contrast", "enabled" if profile["contrast"] == "increased" else "disabled"],
                ["xcrun", "simctl", "spawn", device, "defaults", "write", "com.apple.Accessibility", "ReduceTransparencyEnabled", "-bool", "true" if profile["transparency"] == "reduced" else "false"],
            ]
            if any(run_command(cmd, log, check=False) != 0 for cmd in setup):
                record["status"] = "blocked-accessibility-setup"; continue
            # App startup verifies actual UIKit contrast/transparency values; failed settings cannot silently pass.
            modified = original.with_name(f"quality-{number:02d}.xctestrun")
            modified.write_bytes(plistlib.dumps(patch_test_run(run_data, profile, [case["id"] for case in cases])))
            targets = ["WorkoutCoreTests", "WorkoutUITests"] if number == 0 else ["WorkoutUITests"]
            for target in targets:
                bundle = run_dir / (target + ".xcresult")
                command = ["xcodebuild", "test-without-building", "-xctestrun", str(modified), "-destination", "id=" + device, "-parallel-testing-enabled", "NO", "-resultBundlePath", str(bundle), "-only-testing:" + target]
                code = run_command(command, log, check=False)
                record[target] = {"exitCode": code, "resultBundle": str(bundle)}
                if bundle.exists():
                    export_code = run_command(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle), "--output-path", str(run_dir / (target + "-attachments"))], log, check=False)
                    record[target]["attachmentExportExitCode"] = export_code
            record["status"] = "passed-unreviewed" if all(record[t]["exitCode"] == 0 and record[t].get("attachmentExportExitCode") == 0 for t in targets) else "failed"
    except Exception as error:
        summary["error"] = str(error)
    finally:
        # Only UUIDs created by THIS invocation are shut down/deleted. Never erase a personal device.
        for device in created.values():
            run_command(["xcrun", "simctl", "shutdown", device], log, check=False)
            run_command(["xcrun", "simctl", "delete", device], log, check=False)
        (output / "results.json").write_text(json.dumps(summary, indent=2) + "\n")
    success = bool(results) and len(results) == len(matrix) and all(x["status"] == "passed-unreviewed" for x in results) and "error" not in summary
    print(f"Run finished; {'tests passed, screenshot review still required' if success else 'blocked or failed; inspect results.json and runner.log'}.")
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
