"""Tests of guard.py, the check that what NamusKit publishes names neither the machine it was made on nor, on the
website, anyone's email address, and of the pre-push hook that runs it. Run by build-site.sh before it builds
anything: python3 -I -B -m unittest discover -s Tools/publish-guard -p 'test_*.py'."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

import guard

HOOKS = Path(__file__).resolve().parent / "hooks"

# What a compiled Python file keeps of its source: the path it was compiled from, between bytes that aren't text.
COMPILED = b"\xe3\0\0\0/home/builder/work/catalogs.py\0"


def machine(checkout: str = "/work/NamusKit", names: tuple[str, ...] = ()) -> guard.Machine:
    return guard.Machine(home="/home/builder", checkout=Path(checkout), names=names)


class SiteTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.site = Path(self.folder.name)

    def tearDown(self):
        self.folder.cleanup()

    def write(self, name: str, text: str) -> None:
        file = self.site / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    def problems(self, machine: guard.Machine) -> list[str]:
        return guard.site_problems(self.site, machine, "NamusKit")

    def test_a_site_built_from_a_lowercase_checkout_passes(self):
        self.write("namuskitcore/data/documentation/namuskitcore.json", '{"identifier": "NamusKit.NamusKitCore"}')
        self.assertEqual(self.problems(machine("/work/namuskit")), [])

    def test_common_folder_names_pass_where_they_are_only_words(self):
        self.write("index.html", '<a href="https://example.com/blob/main/docs/KITS.md">src docs swift</a>')
        for checkout in ["/work/src", "/work/docs", "/work/swift"]:
            self.assertEqual(self.problems(machine(checkout)), [], checkout)

    def test_the_checkout_folder_in_a_kits_identifier_fails(self):
        self.write("namuskitcore/metadata.json", '{"bundleID": "wt-site.NamusKitCore"}')
        self.assertEqual(len(self.problems(machine("/work/wt-site"))), 1)

    def test_paths_of_the_machine_fail(self):
        self.write("a.html", "built in /home/builder/x")
        self.write("b.html", "built in /work/NamusKit/Sources")
        self.write("c.html", "built in /Users/someone")
        self.assertEqual(len(self.problems(machine())), 3)

    def test_a_short_machine_name_is_not_looked_for(self):
        self.write("index.html", "Runs on the Mac and iPhone; mac too.")
        self.assertEqual(self.problems(machine(names=("mac",))), [])

    def test_a_long_machine_name_fails_as_a_whole_word_only(self):
        self.write("a.html", "built on builders-laptop today")
        self.write("b.html", "builders-laptops")
        found = self.problems(machine(names=("builders-laptop",)))
        self.assertEqual(found, ["a.html: names this machine (a path or its name)"])

    def test_addresses_at_example_domains_pass(self):
        self.write(
            "index.html",
            "bank.example@other.example ada@example.com a@b.example.org x@y.invalid z@w.test icon@2x.png",
        )
        self.assertEqual(self.problems(machine()), [])

    def test_any_other_address_fails(self):
        self.write("index.html", "write to someone@company.io")
        self.assertEqual(self.problems(machine()), ["index.html: has an email address, someone@company.io"])

    def test_a_binary_file_that_names_the_machine_fails(self):
        (self.site / "catalogs.cpython-315.pyc").write_bytes(COMPILED)
        found = self.problems(machine())
        self.assertEqual(found, ["catalogs.cpython-315.pyc: names this machine (a path or its name)"])

    def test_binary_files_are_not_read_for_addresses(self):
        # Compressed bytes take an address's shape by chance, as a name or path of the machine doesn't.
        (self.site / "image.png").write_bytes(b"\x89PNG\0someone@company.io")
        self.assertEqual(self.problems(machine()), [])


def git_environment(home: Path) -> dict[str, str]:
    """An environment in which git reads none of this machine's settings and commits as a builder at an example
    domain."""
    return {
        "PATH": os.environ["PATH"],
        "HOME": str(home),
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_AUTHOR_NAME": "Builder",
        "GIT_AUTHOR_EMAIL": "builder@example.com",
        "GIT_COMMITTER_NAME": "Builder",
        "GIT_COMMITTER_EMAIL": "builder@example.com",
    }


class Repository:
    """A git repository in a folder of its own."""

    def __init__(self, folder: Path, environment: dict[str, str], bare: bool = False):
        self.folder = folder
        self.environment = environment
        created = subprocess.run(
            ["git", "init", "-q", "--bare" if bare else "--initial-branch=main", str(folder)],
            env=environment,
            capture_output=True,
            text=True,
        )
        assert created.returncode == 0, created.stderr

    def git(self, *arguments: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["git", "-C", str(self.folder), *arguments], env=self.environment, capture_output=True, text=True
        )

    def commit(self, message: str, files: dict[str, bytes | None]) -> str:
        """Writes `files`, or removes those given no bytes, commits them with `message`, and gives the commit's ID."""
        for name, data in files.items():
            file = self.folder / name
            if data is None:
                file.unlink()
            else:
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_bytes(data)
        self.git("add", "-A")
        committed = self.git("commit", "-q", "-m", message)
        assert committed.returncode == 0, committed.stderr
        return self.git("rev-parse", "HEAD").stdout.strip()


class PushTests(unittest.TestCase):
    """What a push would publish is read object by object: every commit, and every file at every commit, text or
    binary."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        (root / "home").mkdir()
        self.repository = Repository(root / "repository", git_environment(root / "home"))

    def problems(self, *revisions: str) -> list[str]:
        return guard.push_problems(self.repository.folder, list(revisions), machine(str(self.repository.folder)))

    def test_a_file_that_names_the_machine_fails_though_a_later_commit_deletes_it(self):
        # How two compiled Python files reached the public history: added, deleted a commit later, pushed together.
        cache = "Tools/__pycache__/catalogs.cpython-315.pyc"
        self.repository.commit("Add the gate", {cache: COMPILED})
        file = self.repository.git("rev-parse", f"HEAD:{cache}").stdout.strip()
        self.repository.commit("No compiled Python", {cache: None})
        self.assertEqual(self.problems("HEAD"), [f"{cache} ({file[:12]}): names this machine (a path or its name)"])

    def test_a_commit_whose_message_names_the_machine_fails(self):
        commit = self.repository.commit("Checked in /home/builder/work", {"README.md": b"A kit.\n"})
        self.assertEqual(self.problems("HEAD"), [f"commit {commit[:12]}: names this machine (a path or its name)"])

    def test_placeholder_paths_and_addresses_in_text_pass(self):
        # The sources hold these as test data, in text that review reads in every diff.
        self.repository.commit(
            "Add a test", {"Tests/LogTests.swift": b'let path = "/Users/someone/Diary.txt" // someone@company.io\n'}
        )
        self.assertEqual(self.problems("HEAD"), [])

    def test_revisions_git_cannot_read_stop_the_check(self):
        self.repository.commit("Add a readme", {"README.md": b"A kit.\n"})
        with self.assertRaises(SystemExit):
            self.problems("no-such-branch")


class HookTests(unittest.TestCase):
    """Git's pre-push hook stops a push that would publish anything naming the machine, and reads only what the
    remote doesn't have yet."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        self.home = root / "home"
        self.home.mkdir()
        environment = git_environment(self.home)
        self.remote = Repository(root / "remote.git", environment, bare=True)
        self.local = Repository(root / "local", environment)
        self.local.git("config", "core.hooksPath", str(HOOKS))
        self.local.git("remote", "add", "origin", str(self.remote.folder))

    def push(self, *options: str) -> subprocess.CompletedProcess[str]:
        return self.local.git("push", "-q", "origin", "main", *options)

    def test_a_push_that_names_the_machine_is_stopped(self):
        cache = "Tools/__pycache__/catalogs.cpython-315.pyc"
        self.local.commit("Add the gate", {cache: b"\xe3\0" + f"{self.home}/work/catalogs.py".encode() + b"\0"})
        self.local.commit("No compiled Python", {cache: None})
        pushed = self.push()
        self.assertNotEqual(pushed.returncode, 0)
        self.assertIn(cache, pushed.stderr)
        self.assertNotEqual(self.remote.git("rev-parse", "--verify", "-q", "main").returncode, 0, "the remote got it")

    def test_what_the_remote_has_is_not_read_again(self):
        self.local.commit("Add a cache", {"cache.pyc": b"\0" + f"{self.home}/work/cache.py".encode()})
        self.assertEqual(self.push("--no-verify").returncode, 0)
        self.local.commit("Add a readme", {"README.md": b"A kit.\n"})
        pushed = self.push()
        self.assertEqual(pushed.returncode, 0, pushed.stderr)


if __name__ == "__main__":
    unittest.main()
