#!/usr/bin/env bash
set -euo pipefail

check_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$check_root"
check_round="${MYWORKOUT_TEST_ROUND:-R0}"
check_build="${MYWORKOUT_TEST_BUILD_NUMBER:-53}"
if [[ ! "$check_round" =~ ^R[0-9][a-z]?$ || ! "$check_build" =~ ^[0-9]+$ ]]; then
    echo 'Use a round such as R0 or R3a and a numeric test build number.' >&2
    exit 2
fi
check_evidence="$check_root/docs/quality/evidence/check-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p -- "$check_evidence"
echo "Evidence: $check_evidence"

# Fail before builds/tests if a high-confidence embedded secret is found. Never
# print matched credential values or an environment dump.
python3 - "$check_root" <<'PY'
import sys
from pathlib import Path
root = Path(sys.argv[1]); sys.path.insert(0, str(root / 'scripts/quality'))
from check_code import scan_sources
problems = scan_sources(root)
for problem in problems: print(problem, file=sys.stderr)
raise SystemExit(1 if problems else 0)
PY

echo 'Running Python quality-tool tests'
python3 -m unittest discover -s Tests/QualityToolTests -v > "$check_evidence/python-tests.log" 2>&1
echo 'Running Swift domain/storage tests'
MYWORKOUT_BENCHMARK_OUTPUT="$check_evidence/performance.json" \
    swift test --build-system native --scratch-path /tmp/myworkout-production-baseline > "$check_evidence/swift-tests.log" 2>&1
echo 'Calculating token contrast and source hints'
python3 scripts/quality/source_hints.py --output "$check_evidence/source-hints.json"
echo 'Preparing isolated iPhone test sources'
python3 scripts/quality/prepare_test_app.py --build-number "$check_build" > "$check_evidence/test-build-config.json"
echo 'Building My Workout Test (separate bundle and data)'
(
    cd -- "$check_root/.build/iphone-test-source"
    APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_TEST_BUILD=1 MYWORKOUT_IOS_SDK_VERSION=27.2 XDG_CACHE_HOME=/tmp/my-workout-build-cache \
        xtool dev build --configuration debug --ipa > "$check_evidence/test-build.log" 2>&1
)
echo 'Building production Release (test code excluded)'
APPIMAGE_EXTRACT_AND_RUN=1 MYWORKOUT_TEST_BUILD=0 MYWORKOUT_IOS_SDK_VERSION=27.2 XDG_CACHE_HOME=/tmp/my-workout-build-cache \
    xtool dev build --configuration release --ipa > "$check_evidence/release-build.log" 2>&1

echo 'Checking logs, warnings, both IPA signatures and identity/isolation'
python3 scripts/quality/finalize_check.py --root "$check_root" --evidence "$check_evidence" --round "$check_round" --build "$check_build"
echo "PASS — code/build checks only. Owner verification still required for $check_round."
