"""Tests of pages.py's reading of the kit map and README. Run by build-site.sh before it builds anything:
python3 -I -m unittest discover -s Tools/docs -p 'test_*.py'."""

import tempfile
import unittest
from pathlib import Path

import pages

KITS = """# The kits

## Layers

| Layer | Kits |
|---|---|
| Base | Core |

## The kits

| # | Kit (product) | Layer | What it gives an app | Wave |
|---|---|---|---|---|
| 1 | NamusKitCore | Base | logging (`LogSink`) | 1 |
| 2 | NamusKitWire | Base | encoding | 1 |

Text after the table.

## Rules
"""

README = """# Kit

A lede.

## The kits

The map is in docs/KITS.md.

Kits ready on `main`:

- **NamusKitCore** (Base): logging.
- **NamusKitWire** (Base): encoding.

## Contributing

- **Website:** not a kit.
"""

# The package's manifest as `swift package dump-package` writes it, with only what the pages read.
MANIFEST = {
    "name": "Kit",
    "platforms": [
        {"options": [], "platformName": "ios", "version": "26.0"},
        {"options": [], "platformName": "macos", "version": "26.0"},
    ],
    "products": [
        {"name": "NamusKitCore", "settings": [], "targets": ["NamusKitCore"], "type": {"library": ["automatic"]}},
        {"name": "NamusKitWire", "settings": [], "targets": ["NamusKitWire"], "type": {"library": ["automatic"]}},
    ],
}

# The map with a kit made only for the package itself, in a layer of its own: a row with no library product, as the
# component gallery's is.
KITS_WITH_PACKAGE_KIT = KITS.replace(
    "| Base | Core |\n", "| Gallery | Gallery |\n| Base | Core |\n"
).replace(
    "| 2 | NamusKitWire | Base | encoding | 1 |\n",
    "| 2 | NamusKitWire | Base | encoding | 1 |\n| 3 | NamusKitGallery | Gallery | no product, samples | 1 |\n",
)


class TableRowsTests(unittest.TestCase):
    def test_reads_the_body_rows_of_the_first_table_under_the_heading(self):
        rows = pages.table_rows(KITS, "The kits")
        self.assertEqual([row[1] for row in rows], ["NamusKitCore", "NamusKitWire"])
        self.assertEqual(rows[0], ["1", "NamusKitCore", "Base", "logging (`LogSink`)", "1"])

    def test_reads_only_its_own_section(self):
        self.assertEqual(pages.table_rows(KITS, "Layers"), [["Base", "Core"]])

    def test_stops_when_the_heading_is_missing(self):
        with self.assertRaises(SystemExit):
            pages.table_rows(KITS, "Nowhere")


class InlineTests(unittest.TestCase):
    def test_code_spans_become_code_and_the_rest_is_escaped(self):
        self.assertEqual(pages.inline("a `<b>` & c"), "a <code>&lt;b&gt;</code> &amp; c")


class WordsTests(unittest.TestCase):
    def test_a_camel_case_name_reads_as_words(self):
        self.assertEqual(pages.words("highContrast"), "High contrast")
        self.assertEqual(pages.words("glass"), "Glass")


class UnlistedTests(unittest.TestCase):
    def test_names_a_built_kit_the_map_does_not_list(self):
        with tempfile.TemporaryDirectory() as folder:
            site = Path(folder)
            for kit in ["namuskitcore", "namuskitextra"]:
                (site / kit / "documentation" / kit).mkdir(parents=True)
            (site / "gallery").mkdir()
            built = pages.built_kits(site)
            self.assertEqual(built, {"namuskitcore", "namuskitextra"})
            self.assertEqual(pages.unlisted(built, ["NamusKitCore", "NamusKitWire"]), ["namuskitextra"])

    def test_the_landing_page_stops_on_an_unlisted_kit(self):
        with tempfile.TemporaryDirectory() as folder:
            root, site = Path(folder) / "root", Path(folder) / "site"
            (root / "docs").mkdir(parents=True)
            (root / "docs/KITS.md").write_text(KITS, encoding="utf-8")
            (root / "README.md").write_text(README, encoding="utf-8")
            (site / "namuskitextra/documentation/namuskitextra").mkdir(parents=True)
            with self.assertRaises(SystemExit) as stopped:
                pages.landing(root, site, "https://example.com/repo", "abc1234", MANIFEST)
            self.assertIn("namuskitextra", str(stopped.exception.code))
            (site / "namuskitextra/documentation/namuskitextra").rmdir()
            (site / "namuskitcore/documentation/namuskitcore").mkdir(parents=True)
            pages.landing(root, site, "https://example.com/repo", "abc1234", MANIFEST)
            self.assertIn('href="namuskitcore/documentation/namuskitcore/"', (site / "index.html").read_text())


class LandingTestCase(unittest.TestCase):
    """Writes the landing page into a folder of its own, for the tests of what it says."""

    def landing(self, readme: str, manifest: dict = MANIFEST, kits: str = KITS) -> Path:
        """The site's folder, after the landing page is written for the map `kits`, `readme` and `manifest`."""
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        root, site = Path(self.folder.name) / "root", Path(self.folder.name) / "site"
        (root / "docs").mkdir(parents=True)
        (root / "docs/KITS.md").write_text(kits, encoding="utf-8")
        (root / "README.md").write_text(readme, encoding="utf-8")
        site.mkdir()
        pages.landing(root, site, "https://example.com/repo", "abc1234", manifest)
        return site


class ReadmeTests(LandingTestCase):
    """The README lists every kit the map does, and no other: a kit it leaves out, as NamusKitCallsRTC was for two
    weeks, is one people reading the repository never hear of."""

    def test_reads_the_kits_the_readme_lists_under_its_heading(self):
        self.assertEqual(pages.readme_kits(README), ["NamusKitCore", "NamusKitWire"])

    def test_the_landing_page_stops_on_a_kit_the_readme_leaves_out(self):
        with self.assertRaises(SystemExit) as stopped:
            self.landing(README.replace("- **NamusKitWire** (Base): encoding.\n", ""))
        self.assertIn("NamusKitWire", str(stopped.exception.code))

    def test_the_landing_page_stops_on_a_kit_the_map_does_not_list(self):
        with self.assertRaises(SystemExit) as stopped:
            self.landing(README.replace("- **NamusKitWire**", "- **NamusKitExtra** (Base): more.\n- **NamusKitWire**"))
        self.assertIn("NamusKitExtra", str(stopped.exception.code))

    def test_the_landing_page_names_the_commit_it_documents(self):
        page = (self.landing(README) / "index.html").read_text(encoding="utf-8")
        self.assertIn('<a href="https://example.com/repo/tree/abc1234">abc1234</a>', page)


class PlatformsTests(LandingTestCase):
    """The landing page names the systems the kits run on as Package.swift declares them, so a new floor there
    reaches the site with nothing else to change."""

    def test_the_landing_page_names_the_platforms_the_manifest_declares(self):
        manifest = {
            "products": MANIFEST["products"],
            "platforms": [
                {"options": [], "platformName": "ios", "version": "26.1"},
                {"options": [], "platformName": "macos", "version": "27.0"},
                {"options": [], "platformName": "visionos", "version": "27.0"},
            ]
        }
        page = (self.landing(README, manifest) / "index.html").read_text(encoding="utf-8")
        self.assertIn("for iOS 26.1, macOS 27 and visionOS 27 or later.", page)

    def test_the_landing_page_stops_on_a_manifest_that_names_no_platform(self):
        with self.assertRaises(SystemExit) as stopped:
            self.landing(README, {**MANIFEST, "platforms": []})
        self.assertIn("names no platform", str(stopped.exception.code))


class ProductsTests(LandingTestCase):
    """Package.swift owns what ships: the landing page lists the kits that are library products, and the README is
    checked against those alone. A kit made only for the package itself, such as the gallery the UI kit's tests draw,
    has a row in the map but no product and no documentation, so neither the page nor the README names it."""

    def test_a_kit_with_no_library_product_is_left_out_of_the_readme_check_and_the_page(self):
        page = (self.landing(README, kits=KITS_WITH_PACKAGE_KIT) / "index.html").read_text(encoding="utf-8")
        self.assertNotIn("NamusKitGallery", page)
        self.assertIn("NamusKitCore", page)
        self.assertIn("Built so far: 0 of the 2 kits", page)

    def test_a_layer_left_with_no_kit_is_left_out(self):
        page = (self.landing(README, kits=KITS_WITH_PACKAGE_KIT) / "index.html").read_text(encoding="utf-8")
        self.assertNotIn('id="gallery"', page)
        self.assertIn('id="base"', page)

    def test_the_landing_page_stops_on_a_manifest_with_no_library_product(self):
        executable = {"name": "tool", "settings": [], "targets": ["tool"], "type": {"executable": None}}
        with self.assertRaises(SystemExit) as stopped:
            self.landing(README, {**MANIFEST, "products": [executable]})
        self.assertIn("no library product", str(stopped.exception.code))


if __name__ == "__main__":
    unittest.main()
