#!/bin/sh
# The release gate: run before a release is tagged, never as part of the everyday tests.
#
#   Tools/release-gate/run.sh [swift test options...]
#
#   1. The gate's own tests.
#   2. Every word in every kit's String Catalog is in every language the package ships, and marked reviewed.
#   3. What the drawn tests assume of the Mac they run on (MachineCanaryTests), by itself: on a Mac that differs
#      the gate stops here, saying how and what it breaks, as CI's macOS job does.
#   4. The whole suite on the Mac with NAMUSKIT_RELEASE_GATE=1: the tests that read the built translations, which the
#      everyday suite skips where the build carried none, run and fail there instead. Eight test cases run at a time,
#      as in CI's macOS job, since how many run at once decides which races a run can meet.
#   5. The whole suite on an iOS simulator, unsigned as in CI, with the same variable. Text grows with Dynamic Type
#      there, so the tests at the largest text size run, and so does the code only iOS builds.
#
# Options go to `swift test`, such as --scratch-path. The Mac suite runs at most eight test cases at a time: Swift
# Testing uses the first width it's given, so a width passed here doesn't replace the gate's; only --no-parallel does.
# It builds with SwiftPM's default build system, which compiles String Catalogs; don't pass --build-system native, which
# ships the raw catalog. SWIFT names the swift to run, "swift" by default (SWIFT="xcrun swift" for Xcode's).
# IOS_DESTINATION names the simulator, as xcodebuild's -destination ("platform=iOS Simulator,id=<udid>"); by default
# it's the first iPhone simulator on the newest iOS (simulator.py). Xcode builds into build/derived-data, which git
# ignores.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
swift=${SWIFT:-swift}

echo "== The gate's own tests"
python3 -I -B -m unittest discover -s "$here" -p 'test_*.py'

echo "== Every word is in every language, and reviewed"
python3 -I -B "$here/catalogs.py" "$root"

cd "$root"
# $swift is left unquoted on purpose, so SWIFT can hold a command and its arguments.
echo "== What the drawn tests assume of this Mac"
$swift test --filter MachineCanaryTests "$@"

echo "== The whole suite on the Mac"
NAMUSKIT_RELEASE_GATE=1 $swift test --experimental-maximum-parallelization-width 8 "$@"

echo "== The whole suite on iOS"
destination=${IOS_DESTINATION:-$(python3 -I -B "$here/simulator.py")}
# xcodebuild gives the tests each TEST_RUNNER_ variable without its prefix. One simulator, not a clone per test target.
TEST_RUNNER_NAMUSKIT_RELEASE_GATE=1 xcodebuild test -quiet -scheme NamusKit-Package -destination "$destination" \
  -derivedDataPath "$root/build/derived-data" -parallel-testing-enabled NO \
  -maximum-concurrent-test-simulator-destinations 1 CODE_SIGNING_ALLOWED=NO
