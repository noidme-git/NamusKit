"""Tests of guard.py, the check that the built site names neither the machine that built it nor anyone's email
address. Run by build-site.sh before it builds anything: python3 -I -m unittest discover -s Tools/docs -p 'test_*.py'."""

import tempfile
import unittest
from pathlib import Path

import guard


def machine(checkout: str = "/work/NamusKit", names: tuple[str, ...] = ()) -> guard.Machine:
    return guard.Machine(home="/home/builder", checkout=Path(checkout), package="NamusKit", names=names)


class GuardTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.site = Path(self.folder.name)

    def tearDown(self):
        self.folder.cleanup()

    def write(self, name: str, text: str) -> None:
        file = self.site / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    def test_a_site_built_from_a_lowercase_checkout_passes(self):
        self.write("namuskitcore/data/documentation/namuskitcore.json", '{"identifier": "NamusKit.NamusKitCore"}')
        self.assertEqual(guard.problems(self.site, machine("/work/namuskit")), [])

    def test_common_folder_names_pass_where_they_are_only_words(self):
        self.write("index.html", '<a href="https://example.com/blob/main/docs/KITS.md">src docs swift</a>')
        for checkout in ["/work/src", "/work/docs", "/work/swift"]:
            self.assertEqual(guard.problems(self.site, machine(checkout)), [], checkout)

    def test_the_checkout_folder_in_a_kits_identifier_fails(self):
        self.write("namuskitcore/metadata.json", '{"bundleID": "wt-site.NamusKitCore"}')
        self.assertEqual(len(guard.problems(self.site, machine("/work/wt-site"))), 1)

    def test_paths_of_the_machine_fail(self):
        self.write("a.html", "built in /home/builder/x")
        self.write("b.html", "built in /work/NamusKit/Sources")
        self.write("c.html", "built in /Users/someone")
        self.assertEqual(len(guard.problems(self.site, machine())), 3)

    def test_a_short_machine_name_is_not_looked_for(self):
        self.write("index.html", "Runs on the Mac and iPhone; mac too.")
        self.assertEqual(guard.problems(self.site, machine(names=("mac",))), [])

    def test_a_long_machine_name_fails_as_a_whole_word_only(self):
        self.write("a.html", "built on builders-laptop today")
        self.write("b.html", "builders-laptops")
        found = guard.problems(self.site, machine(names=("builders-laptop",)))
        self.assertEqual(found, ["a.html: names this machine (a path or its name)"])

    def test_addresses_at_example_domains_pass(self):
        self.write(
            "index.html",
            "bank.example@other.example ada@example.com a@b.example.org x@y.invalid z@w.test icon@2x.png",
        )
        self.assertEqual(guard.problems(self.site, machine()), [])

    def test_any_other_address_fails(self):
        self.write("index.html", "write to someone@company.io")
        self.assertEqual(
            guard.problems(self.site, machine()), ["index.html: has an email address, someone@company.io"]
        )

    def test_binary_files_are_skipped(self):
        (self.site / "image.png").write_bytes(b"\x89PNG\0/Users/someone someone@company.io")
        self.assertEqual(guard.problems(self.site, machine()), [])


if __name__ == "__main__":
    unittest.main()
