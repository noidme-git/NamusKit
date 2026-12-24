#!/usr/bin/env python3
"""Checks that every kit's words are in every language the package ships, and reviewed, before a release is tagged.

Run by run.sh, with python3 -I. It reads each Sources/<Kit>/Resources/*.xcstrings and fails, naming each word, its
language and its plural form, where a word is missing from a language the package ships, or a translation's state is
anything but "translated", such as "needs_review" or "new". The package ships every language any of its catalogues
has: a kit's words show on the same screens as another kit's, so a kit in fewer languages reads in English among words
in the person's language. The everyday tests accept words awaiting review, so a kit can grow before its words are
reviewed; a release can't. CONTRIBUTING.md says how the words were reviewed, and when a word is marked "translated".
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


def catalogs(root: Path) -> list[Path]:
    """Every kit's String Catalogs under `root`'s Sources."""
    return sorted(root.glob("Sources/*/Resources/*.xcstrings"))


def words(catalog: Path) -> dict[str, dict]:
    """A String Catalog's words, by key."""
    return json.loads(catalog.read_text(encoding="utf-8")).get("strings", {})


def shipped_languages(root: Path) -> set[str]:
    """The languages the package at `root` ships: every language any of its catalogues has."""
    return {
        language
        for catalog in catalogs(root)
        for entry in words(catalog).values()
        for language in entry.get("localizations", {})
    }


def problems(root: Path) -> list[str]:
    """What keeps the package at `root` from a release: in each kit's String Catalog, each word missing from a language
    the package ships, and each word, language and form not yet reviewed."""
    languages = sorted(shipped_languages(root))
    found = []
    for catalog in catalogs(root):
        strings = words(catalog)
        for key in sorted(strings):
            localizations = strings[key].get("localizations", {})
            for language in languages:
                if language not in localizations:
                    found.append(f"{catalog}: {key!r} has no {language}")
                    continue
                for category, unit in sorted(units(localizations[language]).items()):
                    state = unit.get("state", "missing")
                    if state != "translated":
                        form = f" ({category})" if category else ""
                        found.append(f"{catalog}: {key!r} in {language}{form} is {state}")
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("root", type=Path, help="the package's root")
    arguments = parser.parse_args()
    found = problems(arguments.root)
    for problem in found:
        print(problem, file=sys.stderr)
    if found:
        print(f"catalogs.py: {len(found)} words await a translation or a review; a release waits for them",
              file=sys.stderr)
        return 1
    languages = ", ".join(sorted(shipped_languages(arguments.root)))
    print(f"catalogs.py: every word in {len(catalogs(arguments.root))} catalogues is in {languages}, and reviewed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
