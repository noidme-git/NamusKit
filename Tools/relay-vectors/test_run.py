"""Tests of run.sh, which makes the relay vectors again and rewrites their manifest, relay-vectors/MANIFEST.json. Each
test runs a copy of run.sh in a package of its own, with SWIFT=true standing in for the vector suites, so only the
manifest's part runs. Run by CI: python3 -I -B -m unittest discover -s Tools/relay-vectors -p 'test_*.py'."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

RUN = Path(__file__).resolve().with_name("run.sh")
# A system no machine reports, so the area's recorded system always differs from the one running the test.
OLDEST = "an older system (0A0)"


class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        root = Path(self.folder.name)
        self.vectors = root / "relay-vectors"
        self.vectors.mkdir()
        self.script = root / "Tools" / "relay-vectors" / "run.sh"
        self.script.parent.mkdir(parents=True)
        shutil.copy(RUN, self.script)

    def tearDown(self):
        self.folder.cleanup()

    def area(self, name: str, *cases: str) -> None:
        lines = "".join(f'{{"expect":{{}},"input":{{"text":"{case}"}},"name":"{case}","v":1}}\n' for case in cases)
        (self.vectors / f"{name}.json").write_text(lines, encoding="utf-8")

    def run_script(self) -> str:
        """Runs run.sh and gives back the manifest it wrote, as text."""
        environment = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "SWIFT": "true"}
        subprocess.run(["sh", str(self.script)], env=environment, capture_output=True, text=True, check=True)
        return (self.vectors / "MANIFEST.json").read_text(encoding="utf-8")

    def test_an_area_whose_file_is_unchanged_keeps_the_system_that_made_it(self):
        self.area("fold", "one", "two")
        self.area("tokens", "three")
        first = self.run_script()
        system = json.loads(first)["areas"]["tokens"]["madeOn"]
        self.assertNotEqual(system, OLDEST)
        # As if both files were made on another, older system.
        made_on_oldest = re.sub(r'"madeOn": "[^"]*"', f'"madeOn": "{OLDEST}"', first)
        (self.vectors / "MANIFEST.json").write_text(made_on_oldest, encoding="utf-8")

        self.area("tokens", "three", "four")
        self.area("weights", "five")
        second = self.run_script()

        areas = json.loads(second)["areas"]
        self.assertEqual(areas["fold"]["madeOn"], OLDEST)
        self.assertEqual(areas["tokens"]["madeOn"], system)
        self.assertEqual(areas["weights"]["madeOn"], system)
        fold = re.search(r'    "fold": \{\n.*?\n    \}', made_on_oldest, re.S).group(0)
        self.assertIn(fold, second, "an unchanged area's lines stay as they were")

    def test_a_first_run_records_this_system_for_every_area(self):
        self.area("fold", "one")
        self.area("tokens", "two")
        areas = json.loads(self.run_script())["areas"]
        self.assertEqual(sorted(areas), ["fold", "tokens"])
        self.assertEqual(areas["fold"]["madeOn"], areas["tokens"]["madeOn"])
        self.assertNotEqual(areas["fold"]["madeOn"], "")


if __name__ == "__main__":
    unittest.main()
