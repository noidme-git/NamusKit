#!/usr/bin/env python3
"""Names the Xcode CI builds NamusKit with, as the line DEVELOPER_DIR=<its Developer folder>, which a step of
.github/workflows/ci.yml appends to $GITHUB_ENV, so the job's later steps build with it. Run with python3 -I, as:

  python3 -I -B Tools/ci/xcode.py [--applications <folder>] [--package <folder>] >> "$GITHUB_ENV"

It reads each Xcode in the applications folder (/Applications) once, whatever links lead to it: its version and build
from its version.plist, and its Swift's version from what its own swift prints. It picks the newest Xcode 27 whose
Swift is the package's Swift tools version or newer (Package.swift's first line): a release before a release
candidate, and never a beta. The runner image tells them apart only by a folder's name, such as
Xcode_27.3_Release_Candidate.app or Xcode_27.4_beta.app, so a link named as a release, such as Xcode_27.3.app, counts
as the folder it leads to. Where none will do, it fails, naming the runner image and each Xcode it has.
"""

from __future__ import annotations

import argparse
import os
import plistlib
import re
import subprocess
import sys
from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from pathlib import Path

# The Xcodes of the runner image the workflow's macOS jobs run on, xcode-27.
MAJOR = 27

# The package CI builds, whose manifest declares the Swift tools version: this repository.
ROOT = Path(__file__).resolve().parents[2]

RELEASE, CANDIDATE, BETA = "release", "release candidate", "beta"

# Where an Xcode keeps its swift, from the Xcode's folder.
SWIFT = Path("Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift")

SWIFT_VERSION = re.compile(r"\bSwift version (\d+(?:\.\d+)*)")
TOOLS_VERSION = re.compile(r"//\s*swift-tools-version:\s*(\d+(?:\.\d+)*)", re.IGNORECASE)


def numbers(version: str) -> tuple[int, ...]:
    """A dotted version's numbers: "27.3" is (27, 3)."""
    return tuple(int(part) for part in version.split("."))


def dotted(version: tuple[int, ...]) -> str:
    """A version as it's written: (6, 4) is "6.4"."""
    return ".".join(str(part) for part in version)


@dataclass(frozen=True)
class Xcode:
    """An Xcode in the applications folder: its own folder, links followed; its version and build; its stage, a release,
    a release candidate or a beta; and its Swift's version, or None where its swift doesn't run."""

    folder: Path
    version: tuple[int, ...]
    build: str
    stage: str
    swift: tuple[int, ...] | None

    def __str__(self) -> str:
        swift = f"Swift {dotted(self.swift)}" if self.swift else "a swift that doesn't run"
        return f"Xcode {dotted(self.version)} ({self.build}), a {self.stage}, with {swift}, at {self.folder}"


def swift_version(printed: str) -> tuple[int, ...] | None:
    """The version of Swift that `swift --version` printed, read after any version of its driver, or None where it
    printed none."""
    found = SWIFT_VERSION.search(printed)
    return numbers(found.group(1)) if found else None


def tools_version(manifest: str) -> tuple[int, ...] | None:
    """The Swift tools version a package manifest declares on its first line, or None where it declares none."""
    found = TOOLS_VERSION.match(manifest.partition("\n")[0])
    return numbers(found.group(1)) if found else None


def stage(folder: str) -> str:
    """Whether the Xcode in a folder of this name is a release, a release candidate or a beta, as the runner image
    names its folders."""
    name = folder.lower()
    if "beta" in name:
        return BETA
    return CANDIDATE if "release_candidate" in name else RELEASE


def swift_of(folder: Path) -> tuple[int, ...] | None:
    """The version of the Swift in the Xcode in `folder`, as its own swift prints it, or None where it doesn't run."""
    try:
        ran = subprocess.run([str(folder / SWIFT), "--version"], capture_output=True, text=True)
    except OSError:
        return None
    return swift_version(ran.stdout) if ran.returncode == 0 else None


def installed(applications: Path) -> list[Xcode]:
    """Each Xcode in `applications`, once, by the folder its links lead to. An app without an Xcode's version.plist
    isn't one."""
    found: dict[Path, Xcode] = {}
    for app in sorted(applications.glob("Xcode*.app")):
        folder = app.resolve()
        if folder in found:
            continue
        try:
            with (folder / "Contents" / "version.plist").open("rb") as file:
                info = plistlib.load(file)
            version = numbers(info["CFBundleShortVersionString"])
        except (OSError, KeyError, ValueError):
            continue
        build = info.get("ProductBuildVersion", "no build")
        found[folder] = Xcode(folder, version, build, stage(folder.name), swift_of(folder))
    return list(found.values())


def choose(xcodes: Iterable[Xcode], swift: tuple[int, ...]) -> Xcode | None:
    """The Xcode to build with: of the Xcode 27s whose Swift is `swift` or newer, the newest release, else the newest
    release candidate; never a beta. None where none will do."""
    usable = [
        xcode for xcode in xcodes
        if xcode.version[0] == MAJOR and xcode.stage != BETA and xcode.swift is not None and xcode.swift >= swift
    ]
    return max(usable, key=lambda xcode: (xcode.stage == RELEASE, xcode.version), default=None)


def image(environment: Mapping[str, str]) -> str:
    """The runner image this runs on, as GitHub's hosted runners name it, or this machine anywhere else."""
    name, version = environment.get("ImageOS"), environment.get("ImageVersion")
    return f"the runner image {name} {version}" if name and version else "this machine"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--applications", type=Path, default=Path("/Applications"), help="the folder of Xcodes")
    parser.add_argument("--package", type=Path, default=ROOT, help="the package's folder, for its tools version")
    options = parser.parse_args()
    manifest = options.package / "Package.swift"
    swift = tools_version(manifest.read_text(encoding="utf-8"))
    if swift is None:
        print(f"xcode.py: {manifest} declares no Swift tools version on its first line", file=sys.stderr)
        return 1
    xcodes = installed(options.applications)
    chosen = choose(xcodes, swift)
    if chosen is None:
        print(
            f"xcode.py: {image(os.environ)} has no Xcode {MAJOR} with Swift {dotted(swift)} or newer, which the "
            "package's Swift tools version needs; it has:",
            *(xcodes or ["no Xcode"]), sep="\n  ", file=sys.stderr,
        )
        return 1
    print(f"xcode.py: building with {chosen}", file=sys.stderr)
    print(f"DEVELOPER_DIR={chosen.folder / 'Contents' / 'Developer'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
