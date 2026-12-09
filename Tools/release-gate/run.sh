#!/bin/sh
# The release gate: run before a release is tagged, never as part of the everyday tests.
#
#   Tools/release-gate/run.sh [swift test options...]
#
#   1. The gate's own tests.
#   2. Every word in every kit's String Catalog is reviewed by a speaker: no "needs_review" or missing language.
#   3. The kits' compiled strings, with NAMUSKIT_RELEASE_GATE=1: the tests that read the built translations, and each
#      language's form for one and for several, run and fail where the build carried no translations, where the
#      everyday suite skips them.
#
# Options go to `swift test`, such as --scratch-path. It builds with SwiftPM's default build system, which compiles
# String Catalogs; don't pass --build-system native, which ships the raw catalog. SWIFT names the swift to run, "swift"
# by default (SWIFT="xcrun swift" for Xcode's).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
swift=${SWIFT:-swift}

echo "== The gate's own tests"
python3 -I -B -m unittest discover -s "$here" -p 'test_*.py'

echo "== Every word is reviewed"
python3 -I -B "$here/catalogs.py" "$root"

echo "== The built translations"
cd "$root"
# $swift is left unquoted on purpose, so SWIFT can hold a command and its arguments.
NAMUSKIT_RELEASE_GATE=1 $swift test "$@" --filter 'NamusKitUITests\.(StringCatalogTests|PluralWordsTests)'
