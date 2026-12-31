#!/bin/bash
# Builds NamusKit's website into one folder, ready for GitHub Pages:
#   - the DocC documentation of every library product in Package.swift, each kit under its own path,
#     <output>/<kit>/documentation/<kit>/, built with Xcode's own tools (no package plugin);
#   - the component gallery: every public NamusKitUI component in every built-in theme, light and dark, drawn by
#     NamusKitUIGallery's tests (WebsiteGalleryTests, in NamusKitUIGalleryTests), at <output>/gallery/;
#   - a landing page, <output>/index.html, listing every library product in Package.swift by layer, as docs/KITS.md
#     places it, with the platforms Package.swift declares, and naming the commit.
#
# Usage: Tools/docs/build-site.sh [options] [output]
#   output                     the website's folder (default: build/site, which git ignores)
#   --derived-data <folder>    Xcode's derived data for the documentation build (default: build/derived-data)
#   --scratch-path <folder>    SwiftPM's build folder for the gallery's tests (default: SwiftPM's own, .build)
#   --hosting-base-path <path> where the site is served from (default: NamusKit, as for
#                              https://<owner>.github.io/NamusKit/)
#   --no-gallery               leave out the gallery, which builds and runs the package's tests on this Mac
# Folders given are taken from where the script is run.
#
# Needs macOS with Xcode 27 or later, and python3. It writes nothing outside the output and build folders, and
# stops if the site names the machine it was built on or publishes an email address (Tools/publish-guard/guard.py).
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
output="$root/build/site"
derived="$root/build/derived-data"
scratch=""
base="NamusKit"
gallery=1
repo="https://github.com/noidme-git/NamusKit"

while [ $# -gt 0 ]; do
  case "$1" in
    --derived-data) derived=$2; shift 2 ;;
    --scratch-path) scratch=$2; shift 2 ;;
    --hosting-base-path) base=${2#/}; base=${base%/}; shift 2 ;;
    --no-gallery) gallery=0; shift ;;
    -h|--help) awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    -*) echo "build-site.sh: unknown option $1" >&2; exit 64 ;;
    *) output=$1; shift ;;
  esac
done
# Every folder given is taken from where the script is run, before it moves to the package's root.
absolute() { mkdir -p "$1" && (cd "$1" && pwd); }
output=$(absolute "$output")
derived=$(absolute "$derived")
[ -n "$scratch" ] && scratch=$(absolute "$scratch")
# The commit the site documents, which its landing page names.
commit=$(git -C "$root" rev-parse --short HEAD)

# The site's own scripts and the guard are checked first, so a broken page or guard stops the build before it starts.
for scripts in Tools/docs Tools/publish-guard; do
  python3 -I -B -m unittest discover --quiet -s "$root/$scripts" -p 'test_*.py'
done

# A folder is emptied only if it's empty or a site this script built: never a folder of anything else.
marker="$output/.namuskit-site"
if [ -n "$(ls -A "$output")" ] && [ ! -e "$marker" ]; then
  echo "build-site.sh: $output isn't empty and wasn't built by this script; give an empty folder" >&2
  exit 1
fi
find "$output" -mindepth 1 -delete
touch "$marker" "$output/.nojekyll"

cd "$root"
# The package's manifest owns the kits and the platforms they need: the documentation below and the landing page
# read both from it.
manifest="$derived/package.json"
xcrun swift package dump-package > "$manifest"
products=$(python3 -I -c '
import json, sys
print("\n".join(p["name"] for p in json.load(sys.stdin)["products"] if "library" in p["type"]))' < "$manifest")

echo "==> Building the documentation of $(echo "$products" | wc -l | tr -d ' ') kits"
# Built for iOS, where every kit builds; the generic destination needs no simulator. Only the kits' own symbols:
# without DOCC_SKIP_SYNTHESIZED_MEMBERS, each SwiftUI view also lists every modifier it inherits from View as a page
# of its own, tens of thousands in all. Each kit's identifier is set, as it would otherwise take the checkout folder's
# name. The archives are left as DocC makes them, for the transform below.
# shellcheck disable=SC2016 # $(PRODUCT_NAME) is Xcode's to expand, for each kit, not the shell's.
xcodebuild docbuild \
  -scheme NamusKit-Package \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$derived" \
  -quiet \
  DOCC_SKIP_SYNTHESIZED_MEMBERS=YES \
  'DOCC_CATALOG_IDENTIFIER=NamusKit.$(PRODUCT_NAME)' \
  DOCC_TRANSFORM_FOR_STATIC_HOSTING=NO

for product in $products; do
  archive=$(find "$derived/Build/Products" -maxdepth 2 -type d -name "$product.doccarchive" | head -n 1)
  if [ -z "$archive" ]; then
    echo "build-site.sh: no documentation was built for $product" >&2
    exit 1
  fi
  folder=$(echo "$product" | tr '[:upper:]' '[:lower:]')
  xcrun docc process-archive transform-for-static-hosting "$archive" \
    --output-path "$output/$folder" \
    --hosting-base-path "$base/$folder"
done

if [ "$gallery" = 1 ]; then
  echo "==> Drawing the component gallery"
  # UTC, so nothing the gallery draws or says depends on where it's built.
  TZ=UTC NAMUSKIT_GALLERY_OUTPUT="$output/gallery" \
    xcrun swift test ${scratch:+--scratch-path "$scratch"} --filter 'WebsiteGalleryTests/writesTheGallery'
  if [ ! -f "$output/gallery/gallery.json" ]; then
    echo "build-site.sh: the gallery's test didn't write the gallery" >&2
    exit 1
  fi
fi

echo "==> Writing the landing page"
python3 -I -B "$root/Tools/docs/pages.py" --root "$root" --site "$output" --repo "$repo" --commit "$commit" \
  --manifest "$manifest"

# The site is public: it must say nothing about the machine that built it, and publish no one's email address.
python3 -I -B "$root/Tools/publish-guard/guard.py" site --site "$output" --checkout "$root" --package NamusKit

pages=$(find "$output" -name index.html | wc -l | tr -d ' ')
images=$(find "$output/gallery" -name '*.avif' 2> /dev/null | wc -l | tr -d ' ')
echo "==> Done: $output ($(du -sh "$output" | cut -f1), $pages pages, $images gallery images)"
