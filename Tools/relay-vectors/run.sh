#!/bin/sh
# Makes the relay vectors again: every kit's vector suites write their areas' files in relay-vectors/, then
# relay-vectors/MANIFEST.json records each file's SHA-256, its count of cases and the system that made it.
# See relay-vectors/README.md.
#
#   Tools/relay-vectors/run.sh [swift test options...]
#
# Options go to `swift test`, such as --scratch-path. SWIFT names the swift to run, "swift" by default
# (SWIFT="xcrun swift" for Xcode's). The fold comes from Foundation, which a new system can change, so run it on the
# oldest system the kits support, and review what changed before committing it.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
swift=${SWIFT:-swift}
# Areas in the order of their names' bytes, whatever the language the shell runs in.
LC_ALL=C
export LC_ALL

cd "$root"

echo "== The vector suites write their areas"
# $swift is left unquoted on purpose, so SWIFT can hold a command and its arguments.
NAMUSKIT_WRITE_RELAY_VECTORS=1 $swift test "$@" --filter VectorTests

echo "== The manifest"
if command -v sw_vers >/dev/null 2>&1; then
    system="$(sw_vers -productName) $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
else
    system=$(uname -sr)
fi

sha256() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | cut -d ' ' -f 1
    else
        sha256sum "$1" | cut -d ' ' -f 1
    fi
}

mkdir -p relay-vectors
manifest=relay-vectors/MANIFEST.json
written=$manifest.new
{
    printf '{\n  "areas": {'
    separator=''
    for file in relay-vectors/*.json; do
        [ -f "$file" ] || continue
        area=$(basename "$file" .json)
        [ "$area" != MANIFEST ] || continue
        cases=$(wc -l <"$file" | tr -d ' ')
        printf '%s\n    "%s": {\n      "cases": %s,\n      "madeOn": "%s",\n      "sha256": "%s"\n    }' \
            "$separator" "$area" "$cases" "$system" "$(sha256 "$file")"
        separator=','
    done
    printf '\n  },\n  "v": 1\n}\n'
} >"$written"
mv "$written" "$manifest"
cat "$manifest"

echo "== Done: review the changes in relay-vectors/ before committing them"
