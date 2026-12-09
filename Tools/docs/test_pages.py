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
            (root / "README.md").write_text("# Kit\n\nA lede.\n", encoding="utf-8")
            (site / "namuskitextra/documentation/namuskitextra").mkdir(parents=True)
            with self.assertRaises(SystemExit) as stopped:
                pages.landing(root, site, "https://example.com/repo")
            self.assertIn("namuskitextra", str(stopped.exception.code))
            (site / "namuskitextra/documentation/namuskitextra").rmdir()
            (site / "namuskitcore/documentation/namuskitcore").mkdir(parents=True)
            pages.landing(root, site, "https://example.com/repo")
            self.assertIn('href="namuskitcore/documentation/namuskitcore/"', (site / "index.html").read_text())


if __name__ == "__main__":
    unittest.main()
