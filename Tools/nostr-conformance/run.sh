#!/bin/sh
# Checks NamusKitNostr against an independent Nostr implementation, nostr-tools, both ways. See README.md.
#
#   Tools/nostr-conformance/run.sh [swift test options...]
#
#   1. NamusKitNostr's conformance tests write its fixtures.
#   2. check.mjs verifies them with nostr-tools, and writes nostr-tools' own from the same parts.
#   3. NamusKitNostr's input tests verify nostr-tools' fixtures.
#
# Options go to both `swift test` runs, such as --scratch-path. SWIFT names the swift to run, "swift" by default
# (SWIFT="xcrun swift" for Xcode's). NOSTR_CONFORMANCE_DIR keeps the fixtures in a folder you choose; otherwise they go
# in a new temporary folder, removed when every check passes.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
swift=${SWIFT:-swift}

# npm ci doesn't hold Node to package.json's "engines", so an older Node, or no npm, is caught here.
if ! command -v node >/dev/null 2>&1 ||
    ! command -v npm >/dev/null 2>&1 ||
    ! node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 20 ? 0 : 1)' >/dev/null 2>&1; then
    echo "run.sh: the check needs Node.js 20 or later, and npm" >&2
    exit 1
fi

if [ ! -f "$here/node_modules/.package-lock.json" ] ||
    [ "$here/package-lock.json" -nt "$here/node_modules/.package-lock.json" ]; then
    echo "== Installing nostr-tools at the versions package-lock.json pins, without install scripts"
    (cd "$here" && npm ci --ignore-scripts --no-audit --no-fund)
fi

if [ -n "${NOSTR_CONFORMANCE_DIR:-}" ]; then
    folder=$NOSTR_CONFORMANCE_DIR
    temporary=false
    mkdir -p "$folder"
else
    folder=$(mktemp -d "${TMPDIR:-/tmp}/nostr-conformance.XXXXXX")
    temporary=true
fi
folder=$(cd "$folder" && pwd)
rm -rf "$folder/namuskit-nostr" "$folder/nostr-tools"
export NOSTR_CONFORMANCE_DIR="$folder"
echo "== Fixtures in $folder"

cd "$root"

echo "== NamusKitNostr writes its fixtures"
# $swift is left unquoted on purpose, so SWIFT can hold a command and its arguments.
$swift test "$@" --filter ConformanceOutputTests
for name in events nip44 gift-wraps filters client-messages relay-messages count-messages; do
    if [ ! -f "$folder/namuskit-nostr/$name.json" ]; then
        echo "run.sh: the Swift tests wrote no $name.json; did the test filter match them?" >&2
        exit 1
    fi
done

echo "== nostr-tools checks them, and writes its own"
node "$here/check.mjs" "$folder"

echo "== NamusKitNostr checks nostr-tools' fixtures"
log="$folder/input-tests.log"
if ! $swift test "$@" --filter ConformanceInputTests >"$log" 2>&1; then
    cat "$log"
    echo "run.sh: NamusKitNostr refused nostr-tools' fixtures; they're in $folder" >&2
    exit 1
fi
if ! grep -q "Suite ConformanceInputTests passed" "$log"; then
    cat "$log"
    echo "run.sh: the input tests didn't run; they're skipped without nostr-tools' fixtures" >&2
    exit 1
fi
grep "Suite ConformanceInputTests passed" "$log"

if [ "$temporary" = true ]; then
    rm -rf "$folder"
fi
echo "== Both ways agree"
