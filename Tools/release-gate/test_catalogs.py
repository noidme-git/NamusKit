"""Tests of catalogs.py, the release gate's check that every kit's words are in every language the package ships, and
reviewed. Run by run.sh before anything else: python3 -I -m unittest discover -s Tools/release-gate -p 'test_*.py'."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import catalogs

HERE = Path(__file__).resolve().parent


def unit(value: str, state: str = "translated") -> dict:
    return {"stringUnit": {"state": state, "value": value}}


def plural(one: dict, other: dict) -> dict:
    return {"variations": {"plural": {"one": one, "other": other}}}


class CatalogsTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)

    def tearDown(self):
        self.folder.cleanup()

    def write(self, kit: str, strings: dict) -> Path:
        file = self.root / "Sources" / kit / "Resources" / "Localizable.xcstrings"
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}), encoding="utf-8")
        return file

    def test_a_reviewed_catalogue_passes(self):
        file = self.write("KitUI", {"Close": {"localizations": {"en": unit("Close"), "hi": unit("बंद करें")}}})
        self.assertEqual(catalogs.problems(self.root), [])

    def test_a_word_awaiting_review_fails(self):
        file = self.write("KitUI", {"Close": {"localizations": {"en": unit("Close"), "hi": unit("बंद", "needs_review")}}})
        self.assertEqual(len(catalogs.problems(self.root)), 1)
        self.assertIn("'Close' in hi is needs_review", catalogs.problems(self.root)[0])

    def test_each_plural_form_is_checked(self):
        forms = plural(unit("केवल %lld बचा है"), unit("केवल %lld बचे हैं", "needs_review"))
        file = self.write("KitUI", {"Only %lld left": {"localizations": {"en": unit("Only %lld left"), "hi": forms}}})
        self.assertEqual(len(catalogs.problems(self.root)), 1)
        self.assertIn("in hi (other) is needs_review", catalogs.problems(self.root)[0])

    def test_each_form_of_a_number_varied_by_its_plural_is_checked(self):
        forms = plural(unit("%arg మిగిలి ఉంది", "needs_review"), unit("%arg మిగిలి ఉన్నాయి"))
        count = {"argNum": 1, "formatSpecifier": "lld", **forms}
        telugu = {**unit("%2$lld లో %1$#@count@"), "substitutions": {"count": count}}
        file = self.write("KitUI", {"%lld of %lld left": {"localizations": {
            "en": unit("%lld of %lld left"), "te": telugu
        }}})
        self.assertEqual(len(catalogs.problems(self.root)), 1)
        self.assertIn("in te (count one) is needs_review", catalogs.problems(self.root)[0])

    def test_a_word_missing_from_a_language_fails(self):
        file = self.write("KitUI", {
            "Close": {"localizations": {"en": unit("Close"), "hi": unit("बंद करें")}},
            "Done": {"localizations": {"en": unit("Done")}},
        })
        self.assertEqual(len(catalogs.problems(self.root)), 1)
        self.assertIn("'Done' has no hi", catalogs.problems(self.root)[0])

    def test_every_kits_catalogue_is_found(self):
        self.write("KitUI", {})
        self.write("KitChatsUI", {})
        self.assertEqual([path.parent.parent.name for path in catalogs.catalogs(self.root)], ["KitChatsUI", "KitUI"])

    def test_the_gate_stops_a_kit_missing_a_language_another_kit_ships(self):
        """The package ships one set of languages: a kit's words shown beside another kit's on the same screen read in
        English among words in the person's language, and VoiceOver switches language between them."""
        self.write("KitUI", {"Close": {"localizations": {"en": unit("Close"), "hi": unit("बंद करें")}}})
        places = self.write("KitPlacesUI", {"Here": {"localizations": {"en": unit("Here")}}})
        gate = subprocess.run(
            [sys.executable, "-I", "-B", str(HERE / "catalogs.py"), str(self.root)], capture_output=True, text=True
        )
        self.assertEqual(gate.returncode, 1)
        self.assertIn(f"{places}: 'Here' has no hi", gate.stderr.splitlines())


if __name__ == "__main__":
    unittest.main()
