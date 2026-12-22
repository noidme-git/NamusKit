#!/usr/bin/env python3
"""Checks that what NamusKit publishes names neither the machine it was made on nor anyone's home folder or email
address. Run with python3 -I, as:

  guard.py site --site <folder> --checkout <root> --package <name>
      by build-site.sh once the site is written, over every file in it;
  guard.py push --checkout <root> -- <revision>...
      by git's pre-push hook beside it (hooks/pre-push), over every object `git rev-list --objects <revision>...`
      lists: each commit, folder and file a push would publish, at every commit it makes. By hand,
      `guard.py push --checkout . -- --all` reads the whole history;
  guard.py tree --checkout <root>
      by CI (.github/workflows/ci.yml) on every push and pull request, over every file git tracks in the checkout, as
      the checkout holds it.

All three read bytes, text or binary, so a compiled file that keeps its source's path, as a Python cache file does,
fails as text would. The site and a push are checked before they leave this machine, and fail, naming what they
found, on what names it:
  - its home folder or the checkout's own path;
  - its names (the host's, short and full, and a Mac's computer name), as whole words, where they're long enough to
    be its own (a short name such as "mac" is a word the documentation uses).
The site also fails on:
  - any user's folder, /Users/;
  - the checkout folder's name where DocC would carry it, as the start of a kit's identifier, <name>.<package>, unless
    the folder has the package's own name;
  - in a text file, an email address but at a domain kept for examples (example, example.com, .org and .net, and
    .example, .invalid, .test and .localhost). Binary files aren't read for addresses: compressed bytes take an
    address's shape by chance, as a machine's path or long name doesn't.
A push isn't checked for those: its history holds placeholder paths and addresses as test data, in text that review
reads in every diff. What review can't read is a binary or generated file, and what such a file gives away is the
machine it was made on.

The tree is checked where CI runs, on a machine that knows nothing of the ones the files were made on, so it looks for
anyone's, and fails on:
  - a home folder, /Users/<name>/ or /home/<name>/, but the one the sources' test data names, /Users/someone/;
  - in a text file, an email address but at a domain kept for examples, as on the site;
  - a file a machine makes for itself: compiled Python (.pyc, __pycache__), Finder's folder settings (.DS_Store) and
    Xcode's state for one person (xcuserdata, .xcuserstate).
It names each file and what it holds, never the folder's name or the address, as CI's log is public.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import socket
import subprocess
import sys
from collections.abc import Iterator, Sequence
from dataclasses import dataclass
from pathlib import Path

# The shortest machine name looked for: a shorter one is too likely a word the documentation uses.
MINIMUM_NAME_LENGTH = 6

# Domains kept for examples by RFC 2606 and RFC 6761, so an address at one is never anyone's.
EXAMPLE_DOMAINS = {"example", "example.com", "example.org", "example.net"}
EXAMPLE_TOP_LEVEL_DOMAINS = {"example", "invalid", "test", "localhost"}

# What looks like an address but is a file, such as "icon@2x.png".
FILE_EXTENSIONS = {"png", "jpg", "jpeg", "gif", "svg", "webp", "pdf", "json", "js", "css", "html"}

EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})")

# Any user's folder on a Mac, which no page of the site has a reason to name.
USER_FOLDER = re.compile(re.escape(b"/Users/"))

# A path in someone's home folder, on a Mac or on Linux, where the path starts rather than inside a web address or
# another path (example.com/home/news/), with the folder's name.
HOME_FOLDER = re.compile(rb"(?<![\w.-])/(?:Users|home)/([\w.-]+)/")

# The one home folder the sources may name, as their test data does.
EXAMPLE_USER = b"someone"

# What a machine makes for itself, which a repository never holds: by a folder or file name anywhere in the path, or
# by the file's ending.
MACHINE_NAMES = {"__pycache__", ".DS_Store", "xcuserdata"}
MACHINE_ENDINGS = (".pyc", ".xcuserstate")

PROBLEM = "names this machine (a path or its name)"


@dataclass(frozen=True)
class Machine:
    """What would name a machine: its home folder, the checkout's path and its names."""

    home: str
    checkout: Path
    names: tuple[str, ...]

    @classmethod
    def this(cls, checkout: Path) -> Machine:
        """The machine this runs on, with `checkout` as the package's root folder."""
        host = socket.gethostname()
        names = (host, host.split(".")[0], computer_name())
        return cls(home=str(Path.home()), checkout=checkout.absolute(), names=tuple(name for name in names if name))


def computer_name() -> str:
    """The name a Mac gives itself, which can differ from its host name; empty elsewhere."""
    if not shutil.which("scutil"):
        return ""
    found = subprocess.run(["scutil", "--get", "ComputerName"], capture_output=True, text=True)
    return found.stdout.strip() if found.returncode == 0 else ""


def machine_patterns(machine: Machine) -> list[re.Pattern[bytes]]:
    """What would name `machine`, in a file's bytes: its folders, as given and with links followed, and its names."""
    folders = {machine.home, str(Path(machine.home).resolve()), str(machine.checkout), str(machine.checkout.resolve())}
    found = [
        re.compile(re.escape(folder.encode())) for folder in sorted(folders) if folder.startswith("/") and folder != "/"
    ]
    for name in sorted(set(machine.names)):
        if len(name) >= MINIMUM_NAME_LENGTH:
            found.append(re.compile(rb"(?<![\w-])" + re.escape(name.encode()) + rb"(?![\w-])"))
    return found


def site_patterns(machine: Machine, package: str) -> list[re.Pattern[bytes]]:
    """What a page of the site mustn't hold: what names `machine`, any user's folder, and the checkout folder's name at
    the start of a kit's identifier."""
    found = machine_patterns(machine) + [USER_FOLDER]
    folder = machine.checkout.name
    if folder and folder.lower() != package.lower():
        found.append(re.compile(rb"(?<![\w.-])" + re.escape(folder.encode()) + rb"\." + re.escape(package.encode())))
    return found


def is_example(domain: str) -> bool:
    """Whether `domain` is kept for examples, and so no one's."""
    domain = domain.lower()
    return domain in EXAMPLE_DOMAINS or any(
        domain.endswith("." + suffix) for suffix in EXAMPLE_DOMAINS | EXAMPLE_TOP_LEVEL_DOMAINS
    )


def addresses(text: str) -> list[str]:
    """The email addresses in `text` at a domain that isn't kept for examples."""
    found = []
    for match in EMAIL.finditer(text):
        domain = match.group(1)
        if is_example(domain) or domain.rsplit(".", 1)[-1].lower() in FILE_EXTENSIONS:
            continue
        found.append(match.group(0))
    return found


def text_of(data: bytes) -> str | None:
    """`data` as text, as grep -I takes it: none for bytes with a NUL or that aren't UTF-8."""
    if b"\0" in data:
        return None
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        return None


def site_problems(site: Path, machine: Machine, package: str) -> list[str]:
    """Each file in `site` that names `machine` or publishes an address, with what it says, from the site's
    folder."""
    found = []
    checks = site_patterns(machine, package)
    for file in sorted(site.rglob("*")):
        if not file.is_file():
            continue
        data = file.read_bytes()
        where = file.relative_to(site)
        if any(check.search(data) for check in checks):
            found.append(f"{where}: {PROBLEM}")
        text = text_of(data)
        for address in sorted(set(addresses(text))) if text is not None else []:
            found.append(f"{where}: has an email address, {address}")
    return found


def pushed_objects(checkout: Path, revisions: Sequence[str]) -> Iterator[tuple[str, bytes]]:
    """Each object `git rev-list --objects <revisions>` lists in `checkout`, as what names it (a commit or tag by its
    ID, a file or folder by its path and ID) and its bytes. Stops the program if git can't list or read them."""
    git = ["git", "-C", str(checkout)]
    listing = subprocess.Popen([*git, "rev-list", "--objects", *revisions], stdout=subprocess.PIPE)
    reader = subprocess.Popen(
        [*git, "cat-file", "--batch=%(objectname) %(objecttype) %(objectsize) %(rest)"],
        stdin=listing.stdout,
        stdout=subprocess.PIPE,
    )
    assert listing.stdout is not None and reader.stdout is not None
    listing.stdout.close()  # cat-file holds the only reader, so rev-list stops if cat-file does
    try:
        for header in iter(reader.stdout.readline, b""):
            fields = header.rstrip(b"\n").decode("utf-8", "replace").split(" ", 3)
            if len(fields) < 3 or not fields[2].isdigit():
                sys.exit(f"guard.py: git couldn't read an object it listed: {' '.join(fields)}")
            name, kind, size = fields[:3]
            path = fields[3] if len(fields) > 3 else ""
            data = reader.stdout.read(int(size))
            reader.stdout.read(1)  # the line feed after each object
            if kind in ("blob", "tree"):
                yield f"{path or '(top folder)'} ({name[:12]})", data
            else:
                yield f"{kind} {name[:12]}", data
    finally:
        reader.stdout.close()
        failed = listing.wait() != 0
        failed = reader.wait() != 0 or failed
    if failed:
        sys.exit(f"guard.py: git couldn't list the objects of {' '.join(revisions)}")


def push_problems(checkout: Path, revisions: Sequence[str], machine: Machine) -> list[str]:
    """Each object a push of `revisions` would publish from `checkout` that names `machine`."""
    checks = machine_patterns(machine)
    found = []
    for where, data in pushed_objects(checkout, revisions):
        if any(check.search(data) for check in checks):
            found.append(f"{where}: {PROBLEM}")
    return found


def tracked_files(checkout: Path) -> Iterator[tuple[str, bytes]]:
    """Each file git tracks in `checkout`, by its path from there, with its bytes as the checkout holds them: a link's
    are the path it leads to, as git keeps it. A file deleted from the checkout, or a submodule's folder, has none.
    Stops the program if git can't list them."""
    listed = subprocess.run(["git", "-C", str(checkout), "ls-files", "-z"], capture_output=True)
    if listed.returncode != 0:
        sys.exit(f"guard.py: git couldn't list the files {checkout} tracks: {os.fsdecode(listed.stderr).strip()}")
    for name in filter(None, listed.stdout.split(b"\0")):
        path = os.fsdecode(name)
        file = checkout / path
        if file.is_symlink():
            yield path, os.fsencode(os.readlink(file))
        elif file.is_file():
            yield path, file.read_bytes()


def file_problems(path: str, data: bytes) -> list[str]:
    """What keeps the file at `path`, from the checkout, holding `data`, out of a public repository: being a file a
    machine makes for itself, naming a home folder, or, in text, an email address outside the example domains."""
    parts = path.split("/")
    if any(part in MACHINE_NAMES for part in parts) or parts[-1].endswith(MACHINE_ENDINGS):
        return [f"{path}: is a file a machine makes for itself; git should ignore it"]
    found = []
    if any(match.group(1) != EXAMPLE_USER for match in HOME_FOLDER.finditer(data)):
        found.append(f"{path}: names a home folder")
    text = text_of(data)
    if text is not None and addresses(text):
        found.append(f"{path}: has an email address outside the example domains")
    return found


def tree_problems(checkout: Path) -> list[str]:
    """What keeps each file git tracks in `checkout` out of a public repository, on whatever machine this runs."""
    return [problem for path, data in tracked_files(checkout) for problem in file_problems(path, data)]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    checks = parser.add_subparsers(dest="check", required=True)
    site = checks.add_parser("site", help="check the built website")
    site.add_argument("--site", type=Path, required=True, help="the website's folder")
    site.add_argument("--checkout", type=Path, required=True, help="the package's root folder")
    site.add_argument("--package", required=True, help="the package's name")
    push = checks.add_parser("push", help="check every object a push would publish")
    push.add_argument("--checkout", type=Path, required=True, help="the repository's root folder")
    push.add_argument("revisions", nargs=argparse.REMAINDER, help="after --, what git rev-list takes")
    tree = checks.add_parser("tree", help="check every file the repository tracks, on any machine")
    tree.add_argument("--checkout", type=Path, required=True, help="the repository's root folder")
    arguments = parser.parse_args()
    if arguments.check == "tree":
        found = tree_problems(arguments.checkout)
        verdict = "the repository tracks what it mustn't publish; take it out"
    elif arguments.check == "site":
        found = site_problems(arguments.site, Machine.this(arguments.checkout), arguments.package)
        verdict = "the site isn't safe to publish"
    else:
        revisions = arguments.revisions[1:] if arguments.revisions[:1] == ["--"] else arguments.revisions
        if not revisions:
            push.error("give the revisions to check after --, as git rev-list takes them")
        found = push_problems(arguments.checkout, revisions, Machine.this(arguments.checkout))
        verdict = "what the push would publish names this machine; take it out before pushing"
    if found:
        print(f"guard.py: {verdict}:", *found, sep="\n  ", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
