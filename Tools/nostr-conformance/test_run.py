"""Tests of run.sh, the Nostr conformance check, with stand-ins for the tools it runs: swift, node, npm and go are
small scripts on a PATH each test makes, which record what they're asked and write the files the real ones would, so
the tests need none of them installed. Run by CI with the other tools' tests:
python3 -I -B -m unittest discover -s Tools/nostr-conformance -p 'test_*.py'."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SCRIPT = HERE / "run.sh"

# The commands run.sh needs besides the four stood in for, linked into each test's PATH from this machine's, so a test
# decides which of the four exist.
COMMANDS = ("cat", "cp", "dirname", "grep", "mkdir", "mktemp", "rm", "sed", "git")

# Text the publish guard refuses in a fixture, built here so that this file, which the guard reads in CI, holds none:
# a path into someone's home folder, and an address at a domain not kept for examples.
HOME_FOLDER = "/home/" + "someone-else/notes"
ADDRESS = "someone" + "@company.io"

# The fixtures each side writes, as run.sh looks for them.
KIT_FIXTURES = ("events", "nip44", "gift-wraps", "filters", "client-messages", "relay-messages", "count-messages")
RELAY_FIXTURES = ("events", "nip44", "gift-wraps")

# The stand-in: one program for the four tools, told which it is. It appends what it was asked to the calls file,
# then does what the plan says for that tool.
STAND_IN = r'''
import json
import os
import sys
from pathlib import Path

tool, arguments = sys.argv[1], sys.argv[2:]
plan = json.loads(Path(os.environ["STAND_IN_PLAN"]).read_text())
watched = ("NOSTR_CONFORMANCE_DIR", "RELAY_CONFORMANCE_WRITE", "GOTOOLCHAIN")
with open(os.environ["STAND_IN_CALLS"], "a", encoding="utf-8") as calls:
    environment = {name: os.environ.get(name) for name in watched}
    calls.write(json.dumps({"tool": tool, "arguments": arguments, "folder": os.getcwd(), "environment": environment}))
    calls.write("\n")


def write(folder, names, text='{"implementation": "a stand-in"}'):
    folder.mkdir(parents=True, exist_ok=True)
    for name in names:
        (folder / f"{name}.json").write_text(plan.get("texts", {}).get(f"{folder.name}/{name}", text))


fixtures = Path(os.environ.get("NOSTR_CONFORMANCE_DIR", "."))
if tool == "go" and arguments == ["env", "GOVERSION"]:
    print(plan["goVersion"])
elif tool == "go" and arguments[:1] == ["test"]:
    write(fixtures / "relay-go", plan["relayFixtures"])
    print(plan["relayLog"])
    sys.exit(plan["relayStatus"])
elif tool == "node" and arguments[:1] == ["-e"]:
    pass  # Node is new enough
elif tool == "node":
    write(Path(arguments[1]) / "nostr-tools", plan["kitFixtures"])
elif tool == "swift" and "ConformanceOutputTests" in arguments:
    write(fixtures / "namuskit-nostr", plan["kitFixtures"])
elif tool == "swift" and "ConformanceInputTests" in arguments:
    print(plan["inputLog"])
    sys.exit(plan["inputStatus"])
'''

# What the relay module's tests print when every conformance test runs.
RELAY_LOG = "\n".join(
    f"--- PASS: {test} (0.01s)"
    for test in (
        "TestConformanceEventsRoundTrip",
        "TestWriteConformanceEvents",
        "TestWriteConformanceNIP44",
        "TestConformanceOpensTheKitsNIP44",
        "TestWriteConformanceGiftWraps",
        "TestConformanceOpensTheKitsGiftWraps",
    )
)

# What the input tests print when every one runs and passes.
INPUT_LOG = "✔ Test signedEvents() passed after 0.010 seconds.\n✔ Suite ConformanceInputTests passed after 0.100 seconds."


class Run:
    """One run of run.sh with stand-ins, in a folder of its own: its exit status, what it printed, and each stand-in's
    calls, in order."""

    def __init__(self, test: unittest.TestCase, missing: tuple[str, ...] = (), **plan: object) -> None:
        self.folder = Path(tempfile.mkdtemp(prefix="nostr-conformance-test."))
        test.addCleanup(shutil.rmtree, self.folder)
        self.fixtures = self.folder / "fixtures"
        tools = self.folder / "bin"
        tools.mkdir()
        for command in COMMANDS:
            found = shutil.which(command)
            if found is None:
                test.skipTest(f"{command} isn't on this machine's PATH")
            (tools / command).symlink_to(found)
        (tools / "python3").symlink_to(sys.executable)
        stand_in = self.folder / "stand_in.py"
        stand_in.write_text(STAND_IN)
        for tool in {"swift", "node", "npm", "go"} - set(missing):
            script = tools / tool
            script.write_text(f"#!/bin/sh\nexec '{sys.executable}' -I -B '{stand_in}' {tool} \"$@\"\n")
            script.chmod(0o755)
        full_plan = {
            "goVersion": "go1.26.3",
            "relayFixtures": list(RELAY_FIXTURES),
            "relayLog": RELAY_LOG,
            "relayStatus": 0,
            "kitFixtures": list(KIT_FIXTURES),
            "inputLog": INPUT_LOG,
            "inputStatus": 0,
        } | plan
        (self.folder / "plan.json").write_text(json.dumps(full_plan))
        calls = self.folder / "calls.jsonl"
        environment = {
            "PATH": str(tools),
            "HOME": str(self.folder),
            "TMPDIR": str(self.folder),
            "GIT_CONFIG_NOSYSTEM": "1",
            "SWIFT": str(tools / "swift"),
            "NOSTR_CONFORMANCE_DIR": str(self.fixtures),
            "STAND_IN_PLAN": str(self.folder / "plan.json"),
            "STAND_IN_CALLS": str(calls),
        }
        finished = subprocess.run(["/bin/sh", str(SCRIPT)], env=environment, capture_output=True, text=True)
        self.status = finished.returncode
        self.output = finished.stdout
        self.errors = finished.stderr
        lines = calls.read_text().splitlines() if calls.exists() else []
        self.calls = [json.loads(line) for line in lines]

    def tools(self) -> list[str]:
        """The stand-ins called, in order, each as its tool and, for swift, the suite it filtered for."""
        return [call["tool"] + "".join(f" {argument}" for argument in call["arguments"] if argument.endswith("Tests"))
                for call in self.calls if call["arguments"][:1] != ["-e"] and call["arguments"][:1] != ["env"]]


class GoRequirementTests(unittest.TestCase):
    """The relay module's tests need Go 1.26, as relay/go.mod says: run.sh stops before building anything without it."""

    def test_without_go_it_says_go_1_26_is_needed_before_building(self):
        run = Run(self, missing=("go",))
        self.assertEqual(run.status, 1)
        self.assertIn("needs Go 1.26 or later", run.errors)
        self.assertEqual([call for call in run.calls if call["tool"] == "swift"], [])

    def test_an_older_go_is_refused_the_same_way(self):
        for version in ("go1.25.5", "go1.9", "go1.2"):
            with self.subTest(version=version):
                run = Run(self, goVersion=version)
                self.assertEqual(run.status, 1)
                self.assertIn("needs Go 1.26 or later", run.errors)
                self.assertEqual([call for call in run.calls if call["tool"] == "swift"], [])

    def test_the_version_is_asked_of_the_go_installed_never_one_go_would_fetch(self):
        run = Run(self)
        asked = [call for call in run.calls if call["tool"] == "go" and call["arguments"] == ["env", "GOVERSION"]]
        self.assertEqual([call["environment"]["GOTOOLCHAIN"] for call in asked], ["local"])


class RelayModuleTests(unittest.TestCase):
    """The relay module's conformance tests run between the kit's two: they open the kit's fixtures, so they come after
    the kit writes them, and write their own, which the kit's input tests read."""

    def test_its_tests_run_after_the_kit_writes_and_before_the_kit_reads(self):
        run = Run(self)
        self.assertEqual(run.status, 0, run.errors)
        self.assertEqual(
            run.tools()[-4:],
            ["swift ConformanceOutputTests", "node", "go", "swift ConformanceInputTests"],
        )

    def test_they_write_into_the_folder_the_kit_wrote_in_for_nostr_seal_and_wrap(self):
        run = Run(self)
        tested = [call for call in run.calls if call["tool"] == "go" and call["arguments"][:1] == ["test"]]
        self.assertEqual(len(tested), 1)
        call = tested[0]
        self.assertEqual(Path(call["folder"]), ROOT / "relay")
        for package in ("./nostr/", "./seal/", "./wrap/"):
            self.assertIn(package, call["arguments"])
        self.assertEqual(call["environment"]["RELAY_CONFORMANCE_WRITE"], "1")
        self.assertEqual(call["environment"]["GOTOOLCHAIN"], "local")
        written = {call["environment"]["NOSTR_CONFORMANCE_DIR"] for call in run.calls if call["tool"] == "swift"}
        self.assertEqual({call["environment"]["NOSTR_CONFORMANCE_DIR"]} | written, {str(run.fixtures)})

    def test_a_test_that_skips_fails_the_run_before_the_kit_reads(self):
        skipped = RELAY_LOG.replace(
            "--- PASS: TestConformanceOpensTheKitsGiftWraps (0.01s)",
            "--- SKIP: TestConformanceOpensTheKitsGiftWraps (0.00s)\n"
            "    conformance_test.go:1: the kits haven't written namuskit-nostr/gift-wraps.json",
        )
        run = Run(self, relayLog=skipped)
        self.assertEqual(run.status, 1)
        self.assertIn("TestConformanceOpensTheKitsGiftWraps", run.output)
        self.assertIn("skipped", run.errors)
        self.assertNotIn("swift ConformanceInputTests", run.tools())

    def test_a_fixture_it_didnt_write_fails_the_run(self):
        run = Run(self, relayFixtures=["events", "nip44"])
        self.assertEqual(run.status, 1)
        self.assertIn("gift-wraps.json", run.errors)
        self.assertNotIn("swift ConformanceInputTests", run.tools())

    def test_a_test_that_fails_stops_the_run_with_its_log(self):
        run = Run(self, relayLog="--- FAIL: TestConformanceOpensTheKitsNIP44 (0.01s)", relayStatus=1)
        self.assertEqual(run.status, 1)
        self.assertIn("--- FAIL: TestConformanceOpensTheKitsNIP44", run.output)
        self.assertIn("relay module refused", run.errors)
        self.assertNotIn("swift ConformanceInputTests", run.tools())


class InputTestsTests(unittest.TestCase):
    """NamusKitNostr's input tests run last, over both implementations' fixtures, and every one must run: a test of an
    implementation's fixtures is skipped when it finds none, so here too a skip is a check not made."""

    def test_an_input_test_that_skips_fails_the_run(self):
        skipped = '➜ Test giftWraps() skipped: "Tools/nostr-conformance/run.sh runs these"\n' + INPUT_LOG
        run = Run(self, inputLog=skipped)
        self.assertEqual(run.status, 1)
        self.assertIn("giftWraps() skipped", run.output)
        self.assertIn("skipped an input test", run.errors)
        self.assertNotIn("== The publish guard", run.output)

    def test_a_skipped_suite_fails_it_too(self):
        skipped = '➜ Suite RelayModule skipped: "Tools/nostr-conformance/run.sh runs these"\n' + INPUT_LOG
        run = Run(self, inputLog=skipped)
        self.assertEqual(run.status, 1)
        self.assertIn("skipped an input test", run.errors)

    def test_a_refusal_stops_the_run_with_the_log_naming_both_implementations(self):
        run = Run(self, inputLog="✘ Test giftWraps() recorded an issue", inputStatus=1)
        self.assertEqual(run.status, 1)
        self.assertIn("✘ Test giftWraps() recorded an issue", run.output)
        self.assertIn("refused nostr-tools' or the relay module's fixtures", run.errors)

    def test_input_tests_that_all_run_and_pass_pass(self):
        run = Run(self)
        self.assertEqual(run.status, 0, run.errors)
        self.assertIn("Suite ConformanceInputTests passed", run.output)


class PublishGuardTests(unittest.TestCase):
    """The fixtures hold only keys and texts the tests made: the publish guard's tree mode reads every one, as CI reads
    the repository, and the run fails on a home folder or an email address in any."""

    def test_a_fixture_naming_a_home_folder_fails_the_run_naming_the_file(self):
        run = Run(self, texts={"relay-go/events": json.dumps({"implementation": "relay-go", "path": HOME_FOLDER})})
        self.assertEqual(run.status, 1)
        self.assertIn("relay-go/events.json: names a home folder", run.errors)
        self.assertIn("more than the keys and texts the tests made", run.errors)

    def test_an_address_outside_the_example_domains_fails_it_too(self):
        run = Run(self, texts={"nostr-tools/nip44": json.dumps({"implementation": "nostr-tools", "contact": ADDRESS})})
        self.assertEqual(run.status, 1)
        self.assertIn("nostr-tools/nip44.json: has an email address", run.errors)

    def test_fixtures_of_keys_and_texts_pass(self):
        run = Run(self)
        self.assertEqual(run.status, 0, run.errors)
        self.assertIn("== The publish guard reads every fixture", run.output)


class ReadmeTests(unittest.TestCase):
    """README.md says how to run the check as run.sh does, and asks for the Go the relay module's go.mod asks for."""

    def run_it(self) -> str:
        readme = (HERE / "README.md").read_text()
        return readme.split("\n## Run it\n", 1)[1].split("\n## ", 1)[0]

    def test_its_command_is_the_scripts_usage_line(self):
        usage = [line.removeprefix("#").strip() for line in SCRIPT.read_text().splitlines()
                 if line.startswith("#   Tools/nostr-conformance/run.sh")]
        commands = [block.split("```", 1)[0].strip() for block in self.run_it().split("```sh")[1:]]
        self.assertEqual(len(usage), 1)
        self.assertEqual(commands, usage)

    def test_it_and_the_script_ask_for_the_go_the_relay_module_needs(self):
        directive = [line.split() for line in (ROOT / "relay" / "go.mod").read_text().splitlines()
                     if line.startswith("go ")]
        major, minor = directive[0][1].split(".")[:2]
        needed = f"Go {major}.{minor} or later"
        self.assertIn(needed, self.run_it())
        script = SCRIPT.read_text()
        self.assertIn(needed, script)
        self.assertIn(f'[ "$go_minor" -lt {minor} ]', script)


if __name__ == "__main__":
    unittest.main()
