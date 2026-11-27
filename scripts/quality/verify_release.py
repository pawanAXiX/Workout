#!/usr/bin/env python3
"""Verify a local ARM64 LiveContainer IPA without installing it or reading app data."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import zipfile


TEST_MARKERS = [b"Copy Safe Test Report", b"Test Lab state component preview", b"com.myworkout.traininglog.test.preferences"]


def verify(path: Path, *, test_app=False):
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() is not None: raise ValueError("Archive CRC check failed")
        names = archive.namelist()
        info_path = next(name for name in names if name.count("/") == 2 and name.endswith(".app/Info.plist"))
        info = plistlib.loads(archive.read(info_path))
        expected_bundle = "com.myworkout.traininglog.test" if test_app else "com.myworkout.traininglog"
        if info["CFBundleIdentifier"] != expected_bundle: raise ValueError("Unexpected bundle ID")
        if test_app and info.get("CFBundleDisplayName") != "My Workout Test": raise ValueError("Incorrect test app display name")
        if test_app and info.get("WorkoutNativeServices") is not False: raise ValueError("Test native services must be disabled")
        if info["MinimumOSVersion"] != "17.0": raise ValueError("Deployment minimum changed")
        binary = archive.read(info_path.rsplit("/", 1)[0] + "/" + info["CFBundleExecutable"])
    markers = [b"--quality-fixture", b"--quality-screen", b"Offline QA provider", b"quality-fixture-", b"QualityOfflineHTTPClient", b"QualityOfflineProtocol"]
    markers += TEST_MARKERS
    found = [marker.decode() for marker in markers if marker in binary]
    if test_app:
        if not all(marker in binary for marker in TEST_MARKERS): raise ValueError("Test Lab not present in test executable")
    elif found: raise ValueError("Debug QA markers leaked into release: " + ", ".join(found))
    magic, cpu, _, _, count, _, _, _ = struct.unpack_from("<8I", binary)
    if magic != 0xfeedfacf or cpu != 0x100000c: raise ValueError("Expected an ARM64 Mach-O executable")
    cursor = 32; signature = None; libraries = []
    for _ in range(count):
        command, size = struct.unpack_from("<II", binary, cursor)
        if command == 0x1d: signature = struct.unpack_from("<II", binary, cursor + 8)
        if command in (0xc, 0x80000018, 0x8000001f):
            offset = cursor + struct.unpack_from("<I", binary, cursor + 8)[0]
            libraries.append(binary[offset:cursor + size].split(b"\0")[0].decode())
        cursor += size
    if not any("libsqlite3" in library for library in libraries): raise ValueError("SQLite linkage missing")
    if signature is None: raise ValueError("Embedded ad-hoc signature missing")
    blob = binary[signature[0]:signature[0] + signature[1]]
    magic, _, count = struct.unpack_from(">III", blob)
    if magic != 0xfade0cc0: raise ValueError("Invalid signature superblob")
    pages = 0
    for index in range(count):
        kind, offset = struct.unpack_from(">II", blob, 12 + 8 * index)
        if kind != 0: continue
        directory = blob[offset:]
        magic, _, version, flags, hash_offset, _, _, slots, limit = struct.unpack_from(">9I", directory)
        hash_size, hash_type, _, shift = struct.unpack_from("4B", directory, 36)
        if magic != 0xfade0c02 or hash_type != 2 or hash_size != 32 or flags & 0x2 == 0: raise ValueError("Expected SHA-256 ad-hoc CodeDirectory")
        if version >= 0x20300:
            wide = struct.unpack_from(">Q", directory, 56)[0]
            if wide: limit = wide
        page_size = 1 << shift
        for slot in range(slots):
            expected = directory[hash_offset + slot * hash_size:hash_offset + (slot + 1) * hash_size]
            actual = hashlib.sha256(binary[slot * page_size:min((slot + 1) * page_size, limit)]).digest()
            if expected != actual: raise ValueError(f"Code page {slot} failed SHA-256 verification")
        pages = slots
    if not pages: raise ValueError("No code pages verified")
    return {"path": str(path), "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"],
            "bundleID": info["CFBundleIdentifier"], "iOSMinimum": info["MinimumOSVersion"], "ipaSHA256": hashlib.sha256(path.read_bytes()).hexdigest(),
            "executableSHA256": hashlib.sha256(binary).hexdigest(), "archiveCRC": "passed", "architecture": "arm64", "sqliteLinked": True,
            "adHocSignature": True, "verifiedCodePages": pages, "debugQAMarkersAbsent": [] if test_app else [marker.decode() for marker in markers],
            "testLabPresent": test_app, "displayName": info.get("CFBundleDisplayName"),
            "privacyManifestPackaged": any(name.endswith("PrivacyInfo.xcprivacy") for name in names),
            "simulatorScreenshots": "not run", "visualReview": "not run", "productionDefinitionOfDone": "not met"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path); parser.add_argument("--output", type=Path)
    parser.add_argument("--test-app", action="store_true")
    args = parser.parse_args()
    result = verify(args.ipa, test_app=args.test_app)
    data = json.dumps(result, indent=2) + "\n"
    if args.output: args.output.write_text(data)
    print(data)


if __name__ == "__main__": main()
