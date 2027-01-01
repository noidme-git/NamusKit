"""Tests of .github/workflows/ci.yml, the checks GitHub's hosted runners make on the public repository: what keeps it
safe to run on anyone's pull request, and what each job runs, on which runner. The workflow is read as text, as block
style YAML, with no YAML parser. Run by CI with the other tools' tests:
python3 -I -B -m unittest discover -s Tools/ci -p 'test_*.py'."""

from __future__ import annotations

import os
import re
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "ci.yml"
RELEASE_GATE = ROOT / "Tools" / "release-gate" / "run.sh"
# The suite the macOS job and the release gate run by itself before the whole one: what the drawn tests assume of a Mac.
CANARY = "MachineCanaryTests"

# A key as the workflow writes one: a plain word, then a colon and a space or the line's end. A key in quotes, a flow
# style mapping, an anchor or an alias isn't one.
KEY = re.compile(r"([A-Za-z_][\w-]*):(?:\s|$)")


def indentation(line: str) -> int:
    return len(line) - len(line.lstrip(" "))


def meaningful(lines: list[str]) -> list[str]:
    """`lines` without blank lines and lines that are only a comment."""
    return [line for line in lines if line.strip() and not line.lstrip().startswith("#")]


def mapping(lines: list[str]) -> dict[str, list[str]]:
    """A block style mapping: each key at the block's own indentation, with its own line and the lines beneath it.
    A line that is neither, or a key given twice, is refused with a ValueError, never passed over."""
    lines = meaningful(lines)
    margin = min((indentation(line) for line in lines), default=0)
    found: dict[str, list[str]] = {}
    entry: list[str] = []
    for line in lines:
        key = KEY.match(line.strip())
        if indentation(line) == margin and key and key.group(1) not in found:
            entry = found[key.group(1)] = [line]
        elif indentation(line) > margin and entry:
            entry.append(line)
        else:
            raise ValueError(f"not a block style mapping's key: {line.strip()}")
    return found


def sequence(lines: list[str]) -> list[list[str]]:
    """A block style sequence's items, each as the lines of a mapping, its dash turned to a space. A line that is
    neither an item's first nor beneath one is refused with a ValueError, never passed over."""
    lines = meaningful(lines)
    margin = min((indentation(line) for line in lines), default=0)
    items: list[list[str]] = []
    for line in lines:
        if indentation(line) == margin and line.lstrip().startswith("- "):
            items.append([line.replace("- ", "  ", 1)])
        elif indentation(line) > margin and items:
            items[-1].append(line)
        else:
            raise ValueError(f"not a block style sequence's item: {line.strip()}")
    return items


def value(entry: list[str] | None) -> str:
    """What follows a key on its own line, without a comment; empty for a missing key."""
    return re.sub(r"\s+#.*$", "", entry[0].split(":", 1)[1]).strip() if entry else ""


def beneath(entry: list[str]) -> dict[str, list[str]]:
    """The mapping beneath a key."""
    return mapping(entry[1:])


def script(step: dict[str, list[str]]) -> list[str]:
    """A step's commands, one a line, a line that ends in a backslash joined to the next."""
    entry = step.get("run")
    if entry is None:
        return []
    lines = [line.strip() for line in entry[1:]] if value(entry) in ("|", "|-") else [value(entry)]
    commands, continued = [], ""
    for line in lines:
        if line.endswith("\\"):
            continued += line[:-1].strip() + " "
        else:
            commands.append(continued + line)
            continued = ""
    return commands


def gate_commands(text: str | None = None) -> list[str]:
    """The release gate's commands, one a line, without comments, a line that ends in a backslash joined to the next."""
    text = RELEASE_GATE.read_text(encoding="utf-8") if text is None else text
    return script({"run": ["run: |", *meaningful(text.splitlines())]})


def run_step(step: dict[str, list[str]], fakes: dict[str, str]) -> subprocess.CompletedProcess[str]:
    """Runs `step`'s commands as GitHub runs a step whose shell is bash, in an empty folder, with only each of `fakes`
    (a command's name and its sh script) and the system's own commands on the PATH."""
    with tempfile.TemporaryDirectory() as folder:
        commands = Path(folder, "bin")
        commands.mkdir()
        for name, body in fakes.items():
            fake = commands / name
            fake.write_text(f"#!/bin/sh\n{body}", encoding="utf-8")
            fake.chmod(0o755)
        return subprocess.run(
            ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", "\n".join(script(step))],
            cwd=folder, env={"PATH": os.pathsep.join([str(commands), "/usr/bin", "/bin"])},
            capture_output=True, text=True, timeout=60, check=False,
        )


def go_list_model(go_sum_complete: bool) -> str:
    """A fake go command for run_step: go list on a repository whose root has go.work using relay/, whose go.sum holds
    every entry it needs or lacks one. It does what the go command did on such a scratch module: in workspace mode a
    missing entry is written to go.work.sum and the command passes; in module mode, in relay/ with GOWORK=off, it fails
    and names the entry; in module mode outside relay/ there is no go.mod; and -e puts an error in the output and
    exits 0."""
    missing = 'echo "missing go.sum entry for module providing package example.com/dep" >&2; exit 1'
    return "\n".join([
        "dir=.",
        'if [ "$1" = -C ]; then dir=$2; shift 2; fi',
        '[ "$1" = list ] || exit 64',
        'case " $* " in *" -e "*) exit 0 ;; esac',
        '[ "$GOWORK" = off ] || exit 0',
        '[ "$dir" = relay ] || { echo "go: go.mod file not found" >&2; exit 1; }',
        "exit 0" if go_sum_complete else missing,
    ]) + "\n"


class Workflow:
    """The workflow file, read into its top-level keys, its jobs and their steps."""

    def __init__(self, text: str):
        self.text = text
        self.top = mapping(text.splitlines())
        self.jobs = {name: beneath(entry) for name, entry in beneath(self.top["jobs"]).items()}

    def steps(self, job: str) -> list[dict[str, list[str]]]:
        return [mapping(item) for item in sequence(self.jobs[job]["steps"][1:])]

    def commands(self, job: str) -> list[str]:
        return [command for step in self.steps(job) for command in script(step)]

    def lines(self, job: str) -> list[str]:
        """Every line of `job`, its key's own and those beneath it, without blank lines and comments."""
        return meaningful(beneath(self.top["jobs"])[job])


def job_span(lines: list[str], job: str) -> tuple[int, int]:
    """Where `job` sits in a workflow's `lines`: the index of its key's line, and of the line after its last."""
    start = lines.index(f"  {job}:")
    after = range(start + 1, len(lines))
    return start, next((index for index in after if meaningful([lines[index]]) and indentation(lines[index]) <= 2),
                       len(lines))


def without_job(text: str, job: str) -> str:
    """A copy of the workflow `text` without `job`."""
    lines = text.splitlines()
    start, end = job_span(lines, job)
    return "\n".join(lines[:start] + lines[end:]) + "\n"


def with_step(text: str, job: str, step: str) -> str:
    """A copy of the workflow `text` in which `job`, whose steps are its last key, ends with `step`, a block style
    sequence item."""
    lines = text.splitlines()
    _, end = job_span(lines, job)
    return "\n".join(lines[:end] + [f"      {line}" for line in step.splitlines()] + lines[end:]) + "\n"


def with_job_key(text: str, job: str, entry: str) -> str:
    """A copy of the workflow `text` in which `job` also has `entry`, a key and the lines beneath it."""
    lines = text.splitlines()
    start, _ = job_span(lines, job)
    return "\n".join(lines[:start + 1] + [f"    {line}" for line in entry.splitlines()] + lines[start + 1:]) + "\n"


class ReaderTests(unittest.TestCase):
    """The checks read the workflow in the block style it's written in. A step written another way is refused, so no
    check passes over its action or its commands, or misreads them."""

    @staticmethod
    def workflow(step: str) -> Workflow:
        """A workflow whose one job has `step` as its one step."""
        lines = "".join(f"      {line}\n" for line in step.splitlines())
        return Workflow(f"jobs:\n  build:\n    steps:\n{lines}")

    def test_a_step_in_block_style_is_read(self):
        steps = self.workflow("- name: Build\n  uses: someone/action@main").steps("build")
        self.assertEqual([value(step.get("uses")) for step in steps], ["someone/action@main"])

    def test_a_step_written_another_way_is_refused(self):
        for step in [
            "- { uses: someone/action@main }",
            '- "uses": someone/action@main',
            "-\n  uses: someone/action@main",
            "- *build",
            "- uses: someone/action@main\n  uses: actions/checkout@v7",
        ]:
            with self.subTest(step=step), self.assertRaises(ValueError):
                self.workflow(step).steps("build")


class WorkflowTestCase(unittest.TestCase):
    def setUp(self):
        self.workflow = Workflow(WORKFLOW.read_text(encoding="utf-8"))

    def assertRunsInOrder(self, job: str, expected: list[str]) -> None:
        """`job` runs each of `expected`, once, in that order, and nothing that builds before xcode.py names the Xcode
        to build with."""
        commands = self.workflow.commands(job)
        self.assertEqual([command for command in commands if command in expected], expected)
        chosen = commands.index('python3 -I -B Tools/ci/xcode.py >> "$GITHUB_ENV"')
        self.assertEqual([command for command in commands[:chosen] if "swift" in command or "xcode" in command], [])


class SafetyTests(WorkflowTestCase):
    """What lets the workflow run on anyone's pull request: it can only read the repository, holds no secret, keeps
    nothing between runs, runs only on GitHub's free runners, and runs only what its pinned actions and the
    repository's own files say."""

    def test_it_runs_on_pushes_to_main_pull_requests_once_a_week_and_on_demand(self):
        triggers = beneath(self.workflow.top["on"])
        self.assertEqual(sorted(triggers), ["pull_request", "push", "schedule", "workflow_dispatch"])
        self.assertEqual(value(beneath(triggers["push"]).get("branches")), "[main]")
        schedule = [mapping(item) for item in sequence(triggers["schedule"][1:])]
        self.assertEqual(len(schedule), 1)
        self.assertRegex(value(schedule[0].get("cron")), r'^"\d+ \d+ \* \* [0-6]"$')

    def test_it_may_only_read_the_repository(self):
        self.assertEqual({key: value(entry) for key, entry in beneath(self.workflow.top["permissions"]).items()},
                         {"contents": "read"})
        for name, job in self.workflow.jobs.items():
            self.assertNotIn("permissions", job, name)

    def test_a_newer_run_for_the_same_ref_cancels_the_older(self):
        concurrency = beneath(self.workflow.top["concurrency"])
        self.assertIn("${{ github.ref }}", value(concurrency.get("group")))
        self.assertEqual(value(concurrency.get("cancel-in-progress")), "true")

    def test_every_step_stops_at_its_first_failing_command(self):
        # GitHub runs a step named as bash with -e and -o pipefail; one that names no shell, without pipefail.
        self.assertEqual(value(beneath(beneath(self.workflow.top["defaults"])["run"]).get("shell")), "bash")

    def test_every_job_has_a_time_limit(self):
        self.assertTrue(self.workflow.jobs)
        for name, job in self.workflow.jobs.items():
            self.assertRegex(value(job.get("timeout-minutes")), r"^\d+$", name)

    def test_every_job_runs_on_a_free_runner_linux_or_the_xcode_27_image(self):
        # The other macOS images have no Xcode with Swift 6.4. A larger runner is billed even for a public repository,
        # and a self-hosted one would run anyone's pull request on the machine that hosts it.
        for name, job in self.workflow.jobs.items():
            self.assertIn(value(job.get("runs-on")), ["ubuntu-latest", "xcode-27"], name)

    def test_every_job_starts_with_a_checkout_that_keeps_no_credentials(self):
        for name in self.workflow.jobs:
            steps = self.workflow.steps(name)
            self.assertTrue(steps, name)
            for index, step in enumerate(steps):
                checkout = value(step.get("uses")).startswith("actions/checkout@")
                self.assertEqual(checkout, index == 0, f"{name}, step {index + 1}")
                if checkout:
                    self.assertEqual(value(beneath(step["with"]).get("persist-credentials")), "false", name)

    def test_every_action_is_pinned_to_a_commit_with_its_tag_beside_it(self):
        actions = [
            step["uses"][0].split(":", 1)[1].strip()
            for name in self.workflow.jobs
            for step in self.workflow.steps(name)
            if "uses" in step
        ]
        self.assertTrue(actions)
        for action in actions:
            self.assertRegex(action, r"^[\w.-]+/[\w./-]+@[0-9a-f]{40} # v\d+(\.\d+)*$")

    def test_no_command_holds_an_expression_a_pull_request_could_fill(self):
        # GitHub writes an expression's value into the script before the shell reads it, so text from a pull request,
        # such as its branch's name, would run as a command. A step reads such values from its environment instead.
        for name in self.workflow.jobs:
            for command in self.workflow.commands(name):
                self.assertNotIn("${{", command, name)

    def test_it_holds_no_secret_cache_pull_request_target_or_private_path(self):
        for forbidden in ["secrets.", "pull_request_target", "actions/cache", "/Users/", "/home/"]:
            self.assertNotIn(forbidden, self.workflow.text)
        for cache in re.findall(r"^\s*cache:\s*(\S*)", self.workflow.text, re.MULTILINE):
            self.assertEqual(cache, "false")


class ToolsJobTests(WorkflowTestCase):
    """The Python checks run on the free Linux runner, which leaves the macOS runners for Swift."""

    def test_it_runs_on_the_free_linux_runner(self):
        self.assertEqual(value(self.workflow.jobs["tools"].get("runs-on")), "ubuntu-latest")

    def test_it_runs_the_tests_of_every_tool_folder_that_has_them(self):
        folders = sorted({path.parent.name for path in ROOT.glob("Tools/*/test_*.py")})
        self.assertLessEqual({"ci", "docs", "publish-guard", "release-gate"}, set(folders))
        commands = self.workflow.commands("tools")
        for folder in folders:
            self.assertIn(f"python3 -I -B -m unittest discover -s Tools/{folder} -p 'test_*.py'", commands)

    def test_it_checks_every_tracked_file_and_then_every_word(self):
        commands = self.workflow.commands("tools")
        checks = ["python3 -I -B Tools/publish-guard/guard.py tree --checkout .",
                  "python3 -I -B Tools/release-gate/catalogs.py ."]
        self.assertEqual([command for command in commands if command in checks], checks)


class RelayJobTests(WorkflowTestCase):
    """The relay module, the Go code in relay/, is checked on the free Linux runner with the Go its go.mod names. Its
    commands run from the repository's root, where go.work uses the module, so ./relay/... names every package in it;
    one loads the module without go.work, as a build of the module alone does. Each check fails on a workflow without
    the relay job (RelayJobCopyTests)."""

    # Loads every package and test that vet and test build, in module mode, where -mod=readonly refuses a go.sum that
    # lacks an entry.
    LOAD_ALONE = "GOWORK=off go -C relay list -deps -test ./... > /dev/null"

    def relay(self) -> dict[str, list[str]]:
        """The relay job, failing the check when the workflow has none."""
        if "relay" not in self.workflow.jobs:
            self.fail(f"no relay job among {sorted(self.workflow.jobs)}")
        return self.workflow.jobs["relay"]

    def test_it_runs_on_the_free_linux_runner_with_a_time_limit_and_only_the_workflows_read_permission(self):
        job = self.relay()
        self.assertEqual(value(job.get("runs-on")), "ubuntu-latest")
        self.assertRegex(value(job.get("timeout-minutes")), r"^\d+$")
        self.assertNotIn("permissions", job)
        self.assertEqual({key: value(entry) for key, entry in beneath(self.workflow.top["permissions"]).items()},
                         {"contents": "read"})

    def test_it_checks_out_keeping_no_credentials_then_sets_up_the_go_relay_go_mod_names_keeping_no_cache(self):
        self.relay()
        checkout, setup, *_ = self.workflow.steps("relay")
        self.assertRegex(value(checkout.get("uses")), r"^actions/checkout@[0-9a-f]{40}$")
        self.assertEqual(value(beneath(checkout["with"]).get("persist-credentials")), "false")
        self.assertRegex(value(setup.get("uses")), r"^actions/setup-go@[0-9a-f]{40}$")
        # setup-go caches the modules it downloads unless told not to.
        self.assertEqual({key: value(entry) for key, entry in beneath(setup["with"]).items()},
                         {"go-version-file": "relay/go.mod", "cache": "false"})

    def test_it_vets_then_tests_every_package_in_relay_with_the_race_detector_from_the_root(self):
        self.relay()
        expected = ["go vet ./relay/...", "go test -race ./relay/..."]
        self.assertEqual([command for command in self.workflow.commands("relay") if command in expected], expected)
        for step in self.workflow.steps("relay"):
            self.assertNotIn("working-directory", step)

    def test_it_and_the_harness_are_the_only_jobs_that_set_up_go(self):
        # Only the relay module is Go: the relay job checks it on every run, the harness job on demand.
        self.relay()
        setting_up_go = [
            name
            for name in self.workflow.jobs
            for step in self.workflow.steps(name)
            if value(step.get("uses")).startswith("actions/setup-go@")
        ]
        self.assertEqual(setting_up_go, ["relay", "harness"])

    def test_every_go_command_runs_with_mod_readonly(self):
        # With -mod=readonly a go command that would need go.mod or go.sum changed fails instead of changing them. From
        # the root it doesn't fail on a go.sum that lacks an entry: go.work puts the go command in workspace mode, which
        # writes the entry to go.work.sum and goes on. Loading the module without go.work does (the next two checks).
        job = self.relay()
        self.assertIn("env", job)
        self.assertEqual({key: value(entry) for key, entry in beneath(job["env"]).items()},
                         {"GOFLAGS": "-mod=readonly"})
        setting = [line.strip() for line in self.workflow.lines("relay") if "GOFLAGS" in line or "-mod=" in line]
        self.assertEqual(setting, ["GOFLAGS: -mod=readonly"])

    def test_it_downloads_and_verifies_the_dependencies_then_loads_the_module_without_go_work_before_it_vets(self):
        # go mod verify checks only the modules in the module cache, and the runner's starts empty.
        self.relay()
        expected = ["go mod download", "go mod verify", self.LOAD_ALONE, "go vet ./relay/..."]
        self.assertEqual([command for command in self.workflow.commands("relay") if command in expected], expected)
        for step in self.workflow.steps("relay"):
            self.assertNotIn("continue-on-error", step)

    def test_a_go_sum_that_lacks_an_entry_fails_it_though_go_work_would_let_it_pass(self):
        # The step that loads the module runs on a model of the go command (go_list_model): only module mode, in relay/
        # without go.work and without -e, fails on the missing entry, and the step has to fail with it.
        self.relay()
        steps = [step for step in self.workflow.steps("relay")
                 if any(re.search(r"\bgo\b.*\blist\b", command) for command in script(step))]
        self.assertEqual(len(steps), 1)
        for complete in [True, False]:
            with self.subTest(go_sum_complete=complete):
                ran = run_step(steps[0], {"go": go_list_model(complete)})
                self.assertEqual(ran.returncode == 0, complete, ran.stdout + ran.stderr)
                self.assertEqual("missing go.sum entry" in ran.stderr, not complete, ran.stderr)

    def test_a_go_file_gofmt_would_change_or_cant_read_fails_it_and_a_changed_one_is_named(self):
        self.relay()
        steps = [step for step in self.workflow.steps("relay") if any("gofmt" in line for line in script(step))]
        self.assertEqual(len(steps), 1)
        # gofmt -l exits 0 when it lists a file, so the step has to fail on what it prints. The fake refuses any
        # arguments but the job's, then prints and exits as gofmt does for a relay/ whose files are all formatted,
        # one with a file it would change, and one with a file it can't read.
        for printed, status, passes in [("", 0, True), ("relay/strict/strict.go", 0, False), ("", 2, False)]:
            with self.subTest(printed=printed, status=status):
                fake = f'[ "$*" = "-l relay" ] || exit 64\n[ -z "{printed}" ] || echo "{printed}"\nexit {status}\n'
                ran = run_step(steps[0], {"gofmt": fake})
                self.assertEqual(ran.returncode == 0, passes, ran.stdout + ran.stderr)
                self.assertIn(printed, ran.stdout + ran.stderr)

    def test_it_never_sets_the_harness_tag_starts_docker_or_reads_a_secret(self):
        # Only the harness runs a real relay, in Docker, behind its build tag and on demand. This job runs on anyone's
        # pull request, so it never builds the harness, starts a container or holds a secret.
        job = self.relay()
        self.assertNotIn("services", job)
        self.assertNotIn("container", job)
        for line in self.workflow.lines("relay"):
            self.assertNotRegex(line, r"-tags\b.*\bharness\b")
            self.assertNotRegex(line, r"(?i)\bdocker\b")
            self.assertNotRegex(line, r"\bsecrets\b|\bgithub\.token\b|\bGITHUB_TOKEN\b")

    def test_it_runs_the_names_test_without_its_list_so_only_its_built_in_checks_apply(self):
        # The list of app and host names stays outside the tree. Without it the names test says so, and still fails on
        # a private key, a secret key, a path into a home folder or an address outside the documentation ranges.
        self.relay()
        self.assertIn('"RELAY_NAMES_FILE"', (ROOT / "relay" / "layout" / "names_test.go").read_text(encoding="utf-8"))
        self.assertIn("go test -race ./relay/...", self.workflow.commands("relay"))
        for line in meaningful(self.workflow.text.splitlines()):
            self.assertNotIn("RELAY_NAMES_FILE", line)


class RelayJobCopyTests(unittest.TestCase):
    """The relay job's checks can fail: each fails on a copy of the workflow without the job, so none passes only
    because it found nothing to check. The safety checks above run on the whole workflow, the relay job too, so it
    keeps every rule the other jobs keep."""

    def setUp(self):
        self.text = WORKFLOW.read_text(encoding="utf-8")

    @staticmethod
    def check(name: str, text: str) -> None:
        """Runs RelayJobTests' check `name` on the workflow `text`."""
        case = RelayJobTests(name)
        case.workflow = Workflow(text)
        getattr(case, name)()

    def test_every_relay_check_fails_on_a_copy_of_the_workflow_without_the_relay_job(self):
        copy = without_job(self.text, "relay")
        self.assertEqual(list(Workflow(copy).jobs), [job for job in Workflow(self.text).jobs if job != "relay"])
        checks = unittest.TestLoader().getTestCaseNames(RelayJobTests)
        self.assertTrue(checks)
        for name in checks:
            with self.subTest(name), self.assertRaises(AssertionError):
                self.check(name, copy)

    def test_loading_the_module_through_go_work_with_e_or_past_a_failure_fails_it(self):
        load = RelayJobTests.LOAD_ALONE
        self.assertIn(load, self.text)
        broken = {
            "from the root, through go.work": "go list -deps -test ./relay/... > /dev/null",
            "in relay/, through go.work": "go -C relay list -deps -test ./... > /dev/null",
            "with -e": "GOWORK=off go -C relay list -e -deps -test ./... > /dev/null",
            "past a failure": f"{load} || true",
        }
        for change, command in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_a_go_sum_that_lacks_an_entry_fails_it_though_go_work_would_let_it_pass",
                           self.text.replace(load, command))

    def test_the_harness_tag_docker_or_a_secret_in_the_relay_job_fails_it(self):
        copies = {
            "the harness tag": "- run: go test -race -tags harness ./relay/...",
            "the harness tag among others": "- run: go test -tags=integration,harness ./relay/...",
            "the harness tag in GOFLAGS": "- env:\n    GOFLAGS: -tags=harness\n  run: go test ./relay/...",
            "a docker command": "- run: docker compose up --detach",
            "a docker action": "- uses: docker://example/relay",
            "a secret": "- env:\n    TOKEN: ${{ secrets.TOKEN }}\n  run: go test ./relay/...",
            "the workflow's token": "- env:\n    TOKEN: ${{ github.token }}\n  run: go test ./relay/...",
        }
        broken = {change: with_step(self.text, "relay", step) for change, step in copies.items()}
        for change, key in [("a service container", "services:\n  relay:\n    image: example/relay"),
                            ("a container for the job", "container: example/go")]:
            broken[change] = with_job_key(self.text, "relay", key)
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_it_never_sets_the_harness_tag_starts_docker_or_reads_a_secret", copy)

    def test_a_names_list_given_to_the_relay_job_fails_it(self):
        broken = {
            "in a step's environment": with_step(
                self.text, "relay", "- env:\n    RELAY_NAMES_FILE: names.txt\n  run: go test ./relay/layout/..."),
            "through GITHUB_ENV": with_step(
                self.text, "relay", '- run: echo "RELAY_NAMES_FILE=names.txt" >> "$GITHUB_ENV"'),
            "in the workflow's environment": "env:\n  RELAY_NAMES_FILE: names.txt\n" + self.text,
        }
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_it_runs_the_names_test_without_its_list_so_only_its_built_in_checks_apply", copy)


class HarnessJobTests(WorkflowTestCase):
    """The harness's tests, behind the harness build tag, run strfry built in Docker from its pinned release, with the
    relay's write policy as its plugin (relay/harness). They run only on demand: never on a push, a pull request or the
    schedule, as building strfry from its source takes the runner a while. They run on the free Linux runner, within a
    time limit, and a run there that finds no Docker fails rather than skips. Each check fails on a workflow without
    the harness job (HarnessJobCopyTests)."""

    # The one condition that runs a job on demand alone: a push, a pull request and the schedule each skip it. GitHub
    # reads a job's if as an expression, so it's written without ${{ }}, in this one spelling.
    ON_DEMAND = "github.event_name == 'workflow_dispatch'"
    # The tests behind the tag, every one run again rather than taken from Go's cache of results, which doesn't know
    # what Docker held; and within a time limit of Go's own, longer than its default ten minutes, which building
    # strfry and waiting on its clock for the facts outlast, and shorter than the job's, so a test that hangs fails
    # naming itself.
    TESTS = "go test -tags harness -count=1 -timeout 40m ./relay/harness/..."
    # The variable that has the harness fail a test that finds no Docker, which it skips elsewhere.
    REQUIRE = "RELAY_HARNESS_REQUIRE_DOCKER"

    def harness(self) -> dict[str, list[str]]:
        """The harness job, failing the check when the workflow has none."""
        if "harness" not in self.workflow.jobs:
            self.fail(f"no harness job among {sorted(self.workflow.jobs)}")
        return self.workflow.jobs["harness"]

    def test_it_runs_only_on_demand_never_on_a_push_a_pull_request_or_the_schedule(self):
        job = self.harness()
        self.assertEqual(value(job.get("if")), self.ON_DEMAND)
        # A job it waited for couldn't start it on another event, but it would tie its run to that job's.
        self.assertNotIn("needs", job)

    def test_it_runs_on_the_free_linux_runner_within_an_hour(self):
        job = self.harness()
        self.assertEqual(value(job.get("runs-on")), "ubuntu-latest")
        minutes = value(job.get("timeout-minutes"))
        self.assertRegex(minutes, r"^\d+$")
        self.assertLessEqual(int(minutes), 60)

    def test_it_checks_out_keeping_no_credentials_then_sets_up_the_go_relay_go_mod_names_keeping_no_cache(self):
        self.harness()
        checkout, setup, *_ = self.workflow.steps("harness")
        self.assertRegex(value(checkout.get("uses")), r"^actions/checkout@[0-9a-f]{40}$")
        self.assertEqual(value(beneath(checkout["with"]).get("persist-credentials")), "false")
        self.assertRegex(value(setup.get("uses")), r"^actions/setup-go@[0-9a-f]{40}$")
        self.assertEqual({key: value(entry) for key, entry in beneath(setup["with"]).items()},
                         {"go-version-file": "relay/go.mod", "cache": "false"})

    def test_go_ends_the_tests_before_the_job_ends(self):
        job = self.harness()
        limit = re.search(r" -timeout (\d+)m ", self.TESTS)
        self.assertIsNotNone(limit)
        self.assertLess(int(limit.group(1)), int(value(job.get("timeout-minutes"))))

    def test_it_runs_the_tagged_tests_with_mod_readonly_and_docker_required(self):
        job = self.harness()
        self.assertIn("env", job)
        self.assertEqual({key: value(entry) for key, entry in beneath(job["env"]).items()},
                         {"GOFLAGS": "-mod=readonly", self.REQUIRE: '"1"'})
        self.assertIn(self.TESTS, self.workflow.commands("harness"))
        for step in self.workflow.steps("harness"):
            self.assertNotIn("continue-on-error", step)
            self.assertNotIn("working-directory", step)


class HarnessJobCopyTests(unittest.TestCase):
    """The harness job's checks can fail: each fails on a copy of the workflow without the job, and on copies whose job
    would run on a push, a pull request or the schedule, or would pass where it found no Docker."""

    def setUp(self):
        self.text = WORKFLOW.read_text(encoding="utf-8")

    @staticmethod
    def check(name: str, text: str) -> None:
        """Runs HarnessJobTests' check `name` on the workflow `text`."""
        case = HarnessJobTests(name)
        case.workflow = Workflow(text)
        getattr(case, name)()

    def test_every_harness_check_fails_on_a_copy_of_the_workflow_without_the_harness_job(self):
        copy = without_job(self.text, "harness")
        self.assertEqual(list(Workflow(copy).jobs), [job for job in Workflow(self.text).jobs if job != "harness"])
        checks = unittest.TestLoader().getTestCaseNames(HarnessJobTests)
        self.assertTrue(checks)
        for name in checks:
            with self.subTest(name), self.assertRaises(AssertionError):
                self.check(name, copy)

    def test_a_condition_that_lets_a_push_a_pull_request_or_the_schedule_run_it_fails_it(self):
        condition = f"    if: {HarnessJobTests.ON_DEMAND}\n"
        self.assertIn(condition, self.text)
        broken = {
            "no condition": self.text.replace(condition, ""),
            "every event but a pull request": self.text.replace(
                condition, "    if: github.event_name != 'pull_request'\n"),
            "on demand or on a push": self.text.replace(
                condition, f"    if: {HarnessJobTests.ON_DEMAND} || github.event_name == 'push'\n"),
            "the schedule": self.text.replace(condition, "    if: github.event_name == 'schedule'\n"),
            "always": self.text.replace(condition, "    if: always()\n"),
        }
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_it_runs_only_on_demand_never_on_a_push_a_pull_request_or_the_schedule", copy)

    def test_a_job_that_ends_before_go_s_time_limit_fails_it(self):
        limit = re.search(r"^  harness:\n(?:    .*\n)*?    timeout-minutes: (\d+)\n", self.text, re.MULTILINE)
        self.assertIsNotNone(limit)
        line = f"    timeout-minutes: {limit.group(1)}\n"
        broken = {"as long as Go's": self.text.replace(line, "    timeout-minutes: 40\n", 1),
                  "shorter": self.text.replace(line, "    timeout-minutes: 30\n", 1)}
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_go_ends_the_tests_before_the_job_ends", copy)

    def test_no_time_limit_or_a_longer_one_fails_it(self):
        limit = re.search(r"^  harness:\n(?:    .*\n)*?    timeout-minutes: (\d+)\n", self.text, re.MULTILINE)
        self.assertIsNotNone(limit)
        line = f"    timeout-minutes: {limit.group(1)}\n"
        broken = {"none": self.text.replace(line, "", 1), "longer than an hour": self.text.replace(
            line, "    timeout-minutes: 61\n", 1)}
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_it_runs_on_the_free_linux_runner_within_an_hour", copy)

    def test_a_run_that_lets_a_missing_docker_or_the_tag_pass_unseen_fails_it(self):
        tests = HarnessJobTests.TESTS
        require = f'      {HarnessJobTests.REQUIRE}: "1"\n'
        self.assertIn(tests, self.text)
        self.assertIn(require, self.text)
        broken = {
            "Docker not required": self.text.replace(require, ""),
            "without the tag": self.text.replace(tests, "go test -count=1 ./relay/harness/..."),
            "results from the cache": self.text.replace(
                tests, "go test -tags harness -timeout 40m ./relay/harness/..."),
            "Go's default time limit": self.text.replace(tests, "go test -tags harness -count=1 ./relay/harness/..."),
            "past a failure": self.text.replace(tests, f"{tests} || true"),
        }
        for change, copy in broken.items():
            with self.subTest(change), self.assertRaises(AssertionError):
                self.check("test_it_runs_the_tagged_tests_with_mod_readonly_and_docker_required", copy)


class MacJobTests(WorkflowTestCase):
    """The package builds and is tested on the Mac, on the one free runner image whose Xcode has Swift 6.4."""

    def test_it_runs_on_the_xcode_27_image(self):
        self.assertEqual(value(self.workflow.jobs["mac"].get("runs-on")), "xcode-27")

    def test_it_picks_the_xcode_shows_it_and_the_machine_then_builds_and_tests_as_the_release_gate_does(self):
        # The machine: its free disk, its system's version, and what a drawn test inherits from it, the display's scale
        # and the accessibility settings. Then the canary by itself, so a Mac the drawn tests can't be read on stops the
        # job there. Then every test, under the gate's variable, at most eight test cases of a bundle at once: Swift
        # Testing otherwise starts them all together, and thousands of drawn tests queue on one main thread, on a
        # runner with 3 cores and 7 GB. The width bounds how many run at once, not which; only --no-parallel would make
        # Swift Testing ignore it.
        self.assertRunsInOrder("mac", [
            'python3 -I -B Tools/ci/xcode.py >> "$GITHUB_ENV"',
            "xcodebuild -version",
            "swift --version",
            "df -h .",
            "sw_vers",
            "osascript -l JavaScript Tools/ci/drawing-settings.js",
            "swift build --build-tests",
            f"swift test --skip-build --filter {CANARY}",
            "NAMUSKIT_RELEASE_GATE=1 swift test --skip-build --experimental-maximum-parallelization-width 8",
            "swift test --package-path Tools/namus",
        ])

    def test_the_release_gate_runs_the_mac_suite_with_this_jobs_options(self):
        # A passing gate stands for a passing job only where both run the suite alike: the width decides which races a
        # run can meet. The job alone skips the build, as it builds in the step before; the gate's caller's options,
        # such as --scratch-path, come last.
        prefix = "NAMUSKIT_RELEASE_GATE=1 swift test "
        job = [command for command in self.workflow.commands("mac") if command.startswith(prefix)]
        self.assertEqual(len(job), 1)
        gate = [command for command in gate_commands() if command.startswith("NAMUSKIT_RELEASE_GATE=1 $swift test ")]
        self.assertEqual(len(gate), 1)
        job_options = [option for option in job[0].split()[3:] if option != "--skip-build"]
        *gate_options, callers = gate[0].split()[3:]
        self.assertEqual(callers, '"$@"')
        self.assertEqual(gate_options, job_options)

    def test_the_canary_is_a_step_of_its_own_that_ends_the_job_when_it_fails(self):
        # Its failure is then the last thing the job's log says. A condition, or going on past it, would let the whole
        # suite run for an hour and bury it.
        steps = [step for step in self.workflow.steps("mac") if any(CANARY in command for command in script(step))]
        self.assertEqual(len(steps), 1)
        self.assertEqual(script(steps[0]), [f"swift test --skip-build --filter {CANARY}"])
        for job_or_step in [self.workflow.jobs["mac"], *self.workflow.steps("mac")]:
            self.assertNotIn("continue-on-error", job_or_step)
            self.assertNotIn("if", job_or_step)

    def test_the_canary_names_a_suite_the_package_has(self):
        # swift test passes when its filter matches nothing, so a suite renamed without this step would be skipped
        # unseen.
        declared = re.compile(rf"^struct {CANARY}\b", re.MULTILINE)
        found = [path for path in ROOT.glob("Tests/**/*.swift") if declared.search(path.read_text(encoding="utf-8"))]
        self.assertEqual(len(found), 1, found)

    def test_the_release_gate_runs_the_canary_before_the_mac_suite(self):
        # So the gate is never less than this job.
        canary = f'$swift test --filter {CANARY} "$@"'
        runs = [command for command in gate_commands() if "$swift test " in command]
        self.assertEqual(len(runs), 2)
        self.assertEqual(runs[0], canary)


class IOSJobTests(WorkflowTestCase):
    """The package is built for an iPhone simulator, and tested on one, on the same image and Xcode as on the Mac."""

    def xcodebuild(self, action: str) -> tuple[str, str]:
        """The condition of the one step that runs `xcodebuild <action>`, and that command."""
        found = [
            (value(step.get("if")), command)
            for step in self.workflow.steps("ios")
            for command in script(step)
            if f"xcodebuild {action} " in command
        ]
        self.assertEqual(len(found), 1, action)
        return found[0]

    def test_it_runs_on_the_xcode_27_image_with_the_same_xcode_and_the_release_gates_simulator(self):
        self.assertEqual(value(self.workflow.jobs["ios"].get("runs-on")), "xcode-27")
        self.assertRunsInOrder("ios", [
            'python3 -I -B Tools/ci/xcode.py >> "$GITHUB_ENV"',
            "destination=$(python3 -I -B Tools/release-gate/simulator.py)",
            'echo "IOS_DESTINATION=$destination" >> "$GITHUB_ENV"',
            "xcodebuild -version",
            "swift --version",
            "df -h .",
            "sw_vers",
        ])

    def test_it_waits_for_the_mac_job_whatever_its_result_unless_the_run_is_cancelled(self):
        # Asked for together, the two xcode-27 jobs got one runner, and the other was cancelled unstarted after 15
        # minutes. A job that needs another runs only once that one has passed, unless its condition calls a status
        # function: !cancelled() runs it after a failure or a time-out too, and skips it once a newer run for the same
        # ref cancels this one. The expression is written out, as YAML reads a leading ! as a tag.
        job = self.workflow.jobs["ios"]
        self.assertEqual(value(job.get("needs")), "mac")
        self.assertEqual(value(job.get("if")), "${{ !cancelled() }}")

    def options(self, command: str, action: str) -> list[str]:
        """What `command`, an `xcodebuild <action>`, passes besides its action, with the gate's names for the simulator
        and the repository's root read as the job's."""
        _, _, options = command.partition(f"xcodebuild {action} ")
        return shlex.split(options.replace('"$destination"', '"$IOS_DESTINATION"').replace('"$root/', '"'))

    def test_every_run_builds_for_testing_and_a_pull_request_does_no_more(self):
        condition, command = self.xcodebuild("build-for-testing")
        self.assertEqual(condition, "")
        for part in ["-scheme NamusKit-Package", '-destination "$IOS_DESTINATION"', "CODE_SIGNING_ALLOWED=NO"]:
            self.assertIn(part, command)
        condition, _ = self.xcodebuild("test-without-building")
        self.assertEqual(condition, "github.event_name != 'pull_request'")

    def test_the_build_and_the_tests_are_steps_of_their_own_and_the_tests_say_how_far_they_are(self):
        # A job cancelled at its time limit then shows which of the two its time went to, and, as each test prints its
        # own time without -quiet, where among the tests. Nothing else builds or tests.
        actions = [(index, command) for index, step in enumerate(self.workflow.steps("ios"))
                   for command in script(step) if re.search(r"\bxcodebuild (?!-version)", command)]
        self.assertEqual(len(actions), 2)
        (build_step, build), (test_step, test) = actions
        self.assertLess(build_step, test_step)
        self.assertIn("xcodebuild build-for-testing ", build)
        self.assertIn("xcodebuild test-without-building ", test)
        self.assertNotIn("-quiet", test.split())
        # The tests find what was built only in the same folder, for the same scheme and simulator.
        build_options = self.options(build, "build-for-testing")
        test_options = self.options(test, "test-without-building")
        for option in ["-scheme", "-destination", "-derivedDataPath"]:
            self.assertEqual(test_options[test_options.index(option) + 1],
                             build_options[build_options.index(option) + 1], option)

    def test_main_the_schedule_and_a_manual_run_test_on_one_simulator_unsigned_as_the_release_gate_does(self):
        # The gate builds and tests in one command, and quietly: nothing cancels it at a time limit. All else that
        # decides what runs, and how, is the same.
        _, command = self.xcodebuild("test-without-building")
        prefix = "TEST_RUNNER_NAMUSKIT_RELEASE_GATE=1 xcodebuild "
        gate = [line for line in gate_commands() if "xcodebuild " in line]
        self.assertEqual(len(gate), 1)
        self.assertTrue(gate[0].startswith(f"{prefix}test "), gate[0])
        self.assertTrue(command.startswith(f"{prefix}test-without-building "), command)
        job_options = self.options(command, "test-without-building")
        self.assertEqual([option for option in self.options(gate[0], "test") if option != "-quiet"], job_options)
        for option, setting in [("-scheme", "NamusKit-Package"), ("-parallel-testing-enabled", "NO"),
                                ("-maximum-concurrent-test-simulator-destinations", "1")]:
            self.assertEqual(job_options[job_options.index(option) + 1], setting)
        self.assertIn("CODE_SIGNING_ALLOWED=NO", job_options)


if __name__ == "__main__":
    unittest.main()
