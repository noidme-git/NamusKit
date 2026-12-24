#!/bin/sh
# Checks NamusKitNostr against two independent Nostr implementations, both ways: nostr-tools, in JavaScript, and the
# relay module's Go packages in relay/. See README.md.
#
#   Tools/nostr-conformance/run.sh [swift test options...]
#
#   1. NamusKitNostr's conformance tests write its fixtures.
#   2. check.mjs verifies them with nostr-tools, and writes nostr-tools' own from the same parts.
#   3. The relay module's conformance tests open NamusKitNostr's NIP-44 payloads and gift wraps, and write their own
#      events, payloads and gift wraps.
#   4. NamusKitNostr's input tests verify nostr-tools' fixtures and the relay module's.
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

# relay/go.mod asks for Go 1.26. GOTOOLCHAIN=local asks the Go installed, which the relay module's tests then run on,
# so go never fetches a newer one: an older Go, or none, is caught here.
go_minor=$(GOTOOLCHAIN=local go env GOVERSION 2>/dev/null | sed -n 's/.*go1\.\([0-9][0-9]*\).*/\1/p')
if [ -z "$go_minor" ] || [ "$go_minor" -lt 26 ]; then
    echo "run.sh: the check needs Go 1.26 or later, for the relay module's tests in relay/" >&2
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
rm -rf "$folder/namuskit-nostr" "$folder/nostr-tools" "$folder/relay-go"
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

echo "== The relay module opens them, and writes its own"
# -count=1 runs them even when Go has their results from an earlier run into the same folder.
log="$folder/relay-tests.log"
if ! (cd "$root/relay" &&
    RELAY_CONFORMANCE_WRITE=1 GOTOOLCHAIN=local go test -count=1 -v -run Conformance ./nostr/ ./seal/ ./wrap/) \
    >"$log" 2>&1; then
    cat "$log"
    echo "run.sh: the relay module refused NamusKitNostr's fixtures, or couldn't write its own; they're in $folder" >&2
    exit 1
fi
# A test skips when it hasn't the fixtures it reads, or isn't told to write, so here a skip is a check not made.
if grep -q -e '--- SKIP:' "$log"; then
    cat "$log"
    echo "run.sh: the relay module skipped a conformance test; the log above says why" >&2
    exit 1
fi
for name in events nip44 gift-wraps; do
    if [ ! -f "$folder/relay-go/$name.json" ]; then
        echo "run.sh: the relay module wrote no $name.json; did its tests run?" >&2
        exit 1
    fi
done

echo "== NamusKitNostr checks nostr-tools' fixtures and the relay module's"
log="$folder/input-tests.log"
if ! $swift test "$@" --filter ConformanceInputTests >"$log" 2>&1; then
    cat "$log"
    echo "run.sh: NamusKitNostr refused nostr-tools' or the relay module's fixtures; they're in $folder" >&2
    exit 1
fi
if ! grep -q "Suite ConformanceInputTests passed" "$log"; then
    cat "$log"
    echo "run.sh: the input tests didn't run; did the test filter match them?" >&2
    exit 1
fi
# The tests of an implementation's fixtures are skipped when they find none, so here too a skip is a check not made.
if grep -q -E '(Test|Suite) [^ ]+ skipped' "$log"; then
    cat "$log"
    echo "run.sh: NamusKitNostr skipped an input test; the log above says why" >&2
    exit 1
fi
grep "Suite ConformanceInputTests passed" "$log"

echo "== The publish guard reads every fixture"
# Its tree mode reads what git tracks, as CI reads the repository, so it reads a copy of the fixtures git tracks.
copy=$(mktemp -d "${TMPDIR:-/tmp}/nostr-conformance-guard.XXXXXX")
cp -R "$folder/namuskit-nostr" "$folder/nostr-tools" "$folder/relay-go" "$copy/"
git -C "$copy" init -q
git -C "$copy" add --force --all
if ! python3 -I -B "$root/Tools/publish-guard/guard.py" tree --checkout "$copy"; then
    rm -rf "$copy"
    echo "run.sh: a fixture holds more than the keys and texts the tests made; they're in $folder" >&2
    exit 1
fi
rm -rf "$copy"

if [ "$temporary" = true ]; then
    rm -rf "$folder"
fi
echo "== All three agree, both ways"
