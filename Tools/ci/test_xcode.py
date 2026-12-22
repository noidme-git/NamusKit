"""Tests of xcode.py, which names the Xcode CI builds NamusKit with. Run by CI with the other tools' tests:
python3 -I -B -m unittest discover -s Tools/ci -p 'test_*.py'."""

from __future__ import annotations

import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import xcode

HERE = Path(__file__).resolve().parent

# What `swift --version` prints: Xcode 27.3's swift, after its driver's version, and a toolchain built for Linux.
XCODE_SWIFT = (
    "swift-driver version: 1.168.6 Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 clang-2100.5.3.3)\n"
    "Target: arm64-apple-macosx27.2.0\n"
)
LINUX_SWIFT = "Swift version 6.2 (swift-6.2-RELEASE)\nTarget: x86_64-unknown-linux-gnu\n"


class Applications:
    """A folder of Xcodes laid out as the runner image lays them out, made for one test."""

    def __init__(self, folder: Path):
        self.folder = folder

    def add(self, name: str, version: str, build: str, swift: str | None) -> None:
        """An Xcode in a folder called `name`, with its version and build, whose swift prints `swift` as its version,
        or fails where `swift` is None."""
        contents = self.folder / name / "Contents"
        contents.mkdir(parents=True)
        with (contents / "version.plist").open("wb") as file:
            plistlib.dump({"CFBundleShortVersionString": version, "ProductBuildVersion": build}, file)
        tool = contents / "Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
        tool.parent.mkdir(parents=True)
        said = f"swift-driver version: 1.168.6 Apple Swift version {swift} (swiftlang-{swift}.3.6)"
        tool.write_text(f"#!/bin/sh\necho '{said}'\n" if swift else "#!/bin/sh\nexit 1\n", encoding="utf-8")
        tool.chmod(0o755)

    def link(self, name: str, to: str) -> None:
        """A link called `name` to the Xcode in `to`, as the image names its default and a candidate's release."""
        (self.folder / name).symlink_to(self.folder / to)


def made(version: str, stage: str = xcode.RELEASE, swift: tuple[int, ...] | None = (6, 4, 4)) -> xcode.Xcode:
    return xcode.Xcode(
        folder=Path(f"/Applications/Xcode_{version}.app"),
        version=tuple(int(part) for part in version.split(".")),
        build="27X1",
        stage=stage,
        swift=swift,
    )


class ReadingTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.applications = Applications(Path(folder.name))

    def test_swifts_version_is_read_after_its_drivers(self):
        self.assertEqual(xcode.swift_version(XCODE_SWIFT), (6, 4, 4))
        self.assertEqual(xcode.swift_version(LINUX_SWIFT), (6, 2))
        self.assertIsNone(xcode.swift_version("swift-driver version: 1.168.6\n"))

    def test_the_tools_version_is_read_from_the_manifests_first_line(self):
        self.assertEqual(xcode.tools_version("// swift-tools-version: 6.4\n// A package.\n"), (6, 4))
        self.assertEqual(xcode.tools_version("// swift-tools-version:5.10.1\n"), (5, 10, 1))
        self.assertIsNone(xcode.tools_version("import PackageDescription\n// swift-tools-version: 6.4\n"))

    def test_each_xcode_is_read_once_and_staged_by_its_real_folders_name(self):
        self.applications.add("Xcode_27.1.app", "27.1", "27A9275", swift="6.4.1")
        self.applications.add("Xcode_27.3_Release_Candidate.app", "27.3", "27C47", swift="6.4.4")
        self.applications.add("Xcode_27.4_beta_2.app", "27.4", "27D5012e", swift="6.5")
        self.applications.link("Xcode.app", "Xcode_27.1.app")
        self.applications.link("Xcode_27.3.app", "Xcode_27.3_Release_Candidate.app")
        xcodes = xcode.installed(self.applications.folder)
        found = sorted((x.folder.name, x.version, x.build, x.stage, x.swift) for x in xcodes)
        self.assertEqual(found, [
            ("Xcode_27.1.app", (27, 1), "27A9275", "release", (6, 4, 1)),
            ("Xcode_27.3_Release_Candidate.app", (27, 3), "27C47", "release candidate", (6, 4, 4)),
            ("Xcode_27.4_beta_2.app", (27, 4), "27D5012e", "beta", (6, 5)),
        ])

    def test_an_xcode_whose_swift_fails_has_none_and_an_app_with_no_version_is_skipped(self):
        self.applications.add("Xcode_27.0.app", "27.0", "27A266a", swift=None)
        (self.applications.folder / "Xcodes.app" / "Contents").mkdir(parents=True)
        found = [(x.folder.name, x.swift) for x in xcode.installed(self.applications.folder)]
        self.assertEqual(found, [("Xcode_27.0.app", None)])


class ChoiceTests(unittest.TestCase):
    def test_the_newest_release_comes_before_a_newer_release_candidate(self):
        chosen = xcode.choose([made("27.1"), made("27.2"), made("27.3", xcode.CANDIDATE)], swift=(6, 4))
        self.assertEqual(chosen, made("27.2"))

    def test_a_release_candidate_is_chosen_where_no_release_has_the_swift(self):
        xcodes = [made("27.1", swift=(6, 3, 2)), made("27.3", xcode.CANDIDATE, swift=(6, 4, 4))]
        self.assertEqual(xcode.choose(xcodes, swift=(6, 4)), made("27.3", xcode.CANDIDATE, swift=(6, 4, 4)))

    def test_a_beta_another_xcode_and_one_without_the_swift_are_never_chosen(self):
        xcodes = [
            made("27.4", xcode.BETA, swift=(6, 5)),
            made("28.0", swift=(6, 5)),
            made("26.6", swift=(6, 4)),
            made("27.0", swift=(6, 3, 2)),
            made("27.2", swift=None),
        ]
        self.assertIsNone(xcode.choose(xcodes, swift=(6, 4)))


class CommandTests(unittest.TestCase):
    """The workflow appends what the command prints to the job's environment, so later steps build with that Xcode."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        (root / "Applications").mkdir()
        self.applications = Applications(root / "Applications")
        self.package = root / "package"
        self.package.mkdir()
        self.declare("6.4")

    def declare(self, tools: str) -> None:
        (self.package / "Package.swift").write_text(f"// swift-tools-version: {tools}\n", encoding="utf-8")

    def run_command(self, **environment: str) -> subprocess.CompletedProcess[str]:
        command = [sys.executable, "-I", "-B", str(HERE / "xcode.py")]
        options = ["--applications", str(self.applications.folder), "--package", str(self.package)]
        return subprocess.run(
            command + options, env={"PATH": os.environ["PATH"], **environment}, capture_output=True, text=True
        )

    def developer_folder(self, name: str) -> str:
        return f"DEVELOPER_DIR={(self.applications.folder / name).resolve()}/Contents/Developer\n"

    def test_it_prints_the_developer_folder_of_the_newest_release(self):
        self.applications.add("Xcode_27.2.app", "27.2", "27B52", swift="6.4.2")
        self.applications.add("Xcode_27.3_Release_Candidate.app", "27.3", "27C47", swift="6.4.4")
        ran = self.run_command()
        self.assertEqual((ran.returncode, ran.stdout), (0, self.developer_folder("Xcode_27.2.app")), ran.stderr)

    def test_on_the_runner_images_own_layout_it_picks_the_newest_release(self):
        # Image 20261216.0451.1's folders and links, as its readme lists them. The readme gives no Swift versions.
        for name, version, build in [("Xcode_27.app", "27.0", "27A266a"), ("Xcode_27.1.app", "27.1", "27A9275"),
                                     ("Xcode_27.2.app", "27.2", "27B52"),
                                     ("Xcode_27.3_Release_Candidate.app", "27.3", "27C47")]:
            self.applications.add(name, version, build, swift="6.4.4")
        for link, folder in [("Xcode_27.0.0.app", "Xcode_27.app"), ("Xcode_27.0.app", "Xcode_27.app"),
                             ("Xcode_27.1.0.app", "Xcode_27.1.app"), ("Xcode.app", "Xcode_27.1.app"),
                             ("Xcode_27.2.0.app", "Xcode_27.2.app"),
                             ("Xcode_27.3.0.app", "Xcode_27.3_Release_Candidate.app"),
                             ("Xcode_27.3.app", "Xcode_27.3_Release_Candidate.app")]:
            self.applications.link(link, folder)
        ran = self.run_command()
        self.assertEqual((ran.returncode, ran.stdout), (0, self.developer_folder("Xcode_27.2.app")), ran.stderr)

    def test_the_swift_it_needs_is_the_packages_tools_version(self):
        self.applications.add("Xcode_27.0.app", "27.0", "27A266a", swift="6.3.2")
        self.declare("6.5")
        self.assertEqual(self.run_command().returncode, 1)
        self.declare("6.2")
        ran = self.run_command()
        self.assertEqual((ran.returncode, ran.stdout), (0, self.developer_folder("Xcode_27.0.app")), ran.stderr)

    def test_with_no_xcode_to_use_it_fails_naming_the_image_and_each_xcode_it_has(self):
        self.applications.add("Xcode_27.0.app", "27.0", "27A266a", swift="6.3.2")
        ran = self.run_command(ImageOS="macos27", ImageVersion="20261216.0451.1")
        self.assertEqual((ran.returncode, ran.stdout), (1, ""))
        self.assertIn("macos27 20261216.0451.1", ran.stderr)
        self.assertIn("Swift 6.4 or newer", ran.stderr)
        self.assertIn("Xcode 27.0 (27A266a), a release, with Swift 6.3.2", ran.stderr)


if __name__ == "__main__":
    unittest.main()
