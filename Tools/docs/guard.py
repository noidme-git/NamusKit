#!/usr/bin/env python3
"""Checks that the built website says nothing about the machine that built it, and publishes no email address.

Run by build-site.sh, with python3 -I, once the site is written. It reads every text file in the site and fails,
naming the files, on:
  - a path of the machine: /Users/, the home folder or the checkout's own path;
  - the checkout folder's name where DocC would carry it, as the start of a kit's identifier, <name>.<Kit>, unless
    the folder has the package's own name (a path that holds it is caught as the checkout's own path);
  - the machine's names, as whole words, where they're long enough to be its own (a short name such as "mac" is a
    word the documentation uses);
  - an email address, but at a domain kept for examples (example, example.com, .org and .net, and .example,
    .invalid, .test and .localhost).
"""

import argparse
import re
import sys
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


@dataclass(frozen=True)
class Machine:
    """What would name the machine the site was built on."""

    home: str
    checkout: Path
    package: str
    names: tuple[str, ...]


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


def patterns(machine: Machine) -> list[re.Pattern[str]]:
    """What would name `machine` in the site's text."""
    found = [re.compile(re.escape("/Users/"))]
    for path in {machine.home, str(machine.checkout)}:
        if path and path != "/":
            found.append(re.compile(re.escape(path)))
    folder = machine.checkout.name
    if folder and folder.lower() != machine.package.lower():
        name = re.escape(folder)
        found.append(re.compile(rf"(?<![\w.-]){name}\.{re.escape(machine.package)}"))
    for name in machine.names:
        if len(name) >= MINIMUM_NAME_LENGTH:
            found.append(re.compile(rf"(?<![\w-]){re.escape(name)}(?![\w-])"))
    return found


def text_files(site: Path):
    """Every file in `site` that's text, with its text, as grep -I takes them."""
    for file in sorted(site.rglob("*")):
        if not file.is_file():
            continue
        data = file.read_bytes()
        if b"\0" in data:
            continue
        try:
            yield file, data.decode("utf-8")
        except UnicodeDecodeError:
            continue


def problems(site: Path, machine: Machine) -> list[str]:
    """Each file in `site` that names `machine` or publishes an address, with what it says, from the site's
    folder."""
    found = []
    checks = patterns(machine)
    for file, text in text_files(site):
        where = file.relative_to(site)
        if any(check.search(text) for check in checks):
            found.append(f"{where}: names this machine (a path or its name)")
        for address in sorted(set(addresses(text))):
            found.append(f"{where}: has an email address, {address}")
    return found


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--site", type=Path, required=True, help="the website's folder")
    parser.add_argument("--checkout", type=Path, required=True, help="the package's root folder")
    parser.add_argument("--package", required=True, help="the package's name")
    parser.add_argument("--home", default="", help="the home folder")
    parser.add_argument("--name", action="append", default=[], help="a name of the machine; may be repeated")
    arguments = parser.parse_args()
    machine = Machine(
        home=arguments.home,
        checkout=arguments.checkout,
        package=arguments.package,
        names=tuple(name for name in arguments.name if name),
    )
    found = problems(arguments.site, machine)
    if found:
        print("guard.py: the site isn't safe to publish:", *found, sep="\n  ", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
