#!/usr/bin/env python3
"""Checks that every word in every kit's String Catalog has been reviewed, before a release is tagged.

Run by run.sh, with python3 -I. It reads each Sources/<Kit>/Resources/*.xcstrings and fails, naming each word, its
language and its plural form, where a translation's state is anything but "translated", such as "needs_review" or
"new", or where a word is missing from a language the catalogue ships. The everyday tests accept words awaiting review,
so a kit can grow before a speaker has read its words; a release can't.
"""

import argparse
import json
import sys
from pathlib import Path


def units(localization: dict) -> dict[str, dict]:
    """A language's forms of one word, by plural category, or "" for one string. A string with one of its numbers
    varied by that number's plural, through a substitution, adds each of that number's forms, named by the
    substitution and the category, such as "count one"."""
    plural = localization.get("variations", {}).get("plural")
    if plural is not None:
        return {category: form.get("stringUnit", {}) for category, form in plural.items()}
    found = {"": localization.get("stringUnit", {})}
    for name, substitution in localization.get("substitutions", {}).items():
        for category, form in substitution.get("variations", {}).get("plural", {}).items():
            found[f"{name} {category}"] = form.get("stringUnit", {})
    return found


def problems(catalog: Path) -> list[str]:
    """What keeps `catalog` from a release: each word, language and form not yet reviewed."""
    data = json.loads(catalog.read_text(encoding="utf-8"))
    strings = data.get("strings", {})
    languages = {language for entry in strings.values() for language in entry.get("localizations", {})}
    found = []
    for key in sorted(strings):
        localizations = strings[key].get("localizations", {})
        for language in sorted(languages):
            if language not in localizations:
                found.append(f"{catalog}: {key!r} has no {language}")
                continue
            for category, unit in sorted(units(localizations[language]).items()):
                state = unit.get("state", "missing")
                if state != "translated":
                    form = f" ({category})" if category else ""
                    found.append(f"{catalog}: {key!r} in {language}{form} is {state}")
    return found


def catalogs(root: Path) -> list[Path]:
    """Every kit's String Catalogs under `root`'s Sources."""
    return sorted(root.glob("Sources/*/Resources/*.xcstrings"))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("root", type=Path, help="the package's root")
    arguments = parser.parse_args()
    found = [problem for catalog in catalogs(arguments.root) for problem in problems(catalog)]
    for problem in found:
        print(problem, file=sys.stderr)
    if found:
        print(f"catalogs.py: {len(found)} words await a speaker's review; a release waits for them", file=sys.stderr)
        return 1
    print(f"catalogs.py: every word in {len(catalogs(arguments.root))} catalogues is reviewed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
