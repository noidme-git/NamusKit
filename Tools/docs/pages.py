#!/usr/bin/env python3
"""Writes the website's own pages around the DocC documentation: the landing page and the component gallery's page.

Run by build-site.sh, with python3 -I. It reads the kit map (docs/KITS.md), the README's first paragraph and its list
of kits, the package's manifest as `swift package dump-package` writes it (for the platforms, and for the library
products, which are the kits the landing page lists), the folders the DocC documentation was written to, and the
gallery's manifest (gallery/gallery.json, written by NamusKitUIGallery's tests, WebsiteGalleryTests in
NamusKitUIGalleryTests). It writes plain HTML and CSS: no scripts, no trackers, no fonts or files from anywhere else.
"""

import argparse
import html
import json
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent

# How each Apple platform's name is written, from the name a package manifest gives it.
PLATFORM_NAMES = {
    "ios": "iOS",
    "macos": "macOS",
    "maccatalyst": "Mac Catalyst",
    "tvos": "tvOS",
    "watchos": "watchOS",
    "visionos": "visionOS",
}


def inline(markdown: str) -> str:
    """Markdown text with `code` spans, as HTML; everything else escaped."""
    parts = markdown.split("`")
    return "".join(
        f"<code>{html.escape(part)}</code>" if index % 2 else html.escape(part)
        for index, part in enumerate(parts)
    )


def table_rows(markdown: str, heading: str) -> list[list[str]]:
    """The body rows of the first table under `## heading`, each as its cells."""
    section = markdown.split(f"\n## {heading}\n", 1)
    if len(section) < 2:
        sys.exit(f"pages.py: docs/KITS.md has no '## {heading}' section")
    rows = []
    for line in section[1].split("\n## ", 1)[0].splitlines():
        if not line.startswith("|"):
            if rows:
                break
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if all(set(cell) <= set("-: ") for cell in cells):
            continue
        rows.append(cells)
    return rows[1:]  # without the header


def words(name: str) -> str:
    """A camel-case name in words: "highContrast" as "High contrast"."""
    spaced = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", name)
    return spaced[:1].upper() + spaced[1:].lower()


def built_kits(site: Path) -> set[str]:
    """The folders in `site` that hold a kit's DocC documentation, at <kit>/documentation/<kit>/."""
    return {
        folder.name for folder in site.iterdir() if (folder / "documentation" / folder.name).is_dir()
    }


def unlisted(built: set[str], products: list[str]) -> list[str]:
    """The built kits' folders that no product in the kit map names, which the landing page would never link."""
    listed = {product.lower() for product in products}
    return sorted(built - listed)


def platforms(manifest: dict) -> str:
    """The platforms the package's manifest declares, each at its oldest version: "iOS 26 and macOS 26"."""
    named = [
        f'{PLATFORM_NAMES.get(platform["platformName"], platform["platformName"])} '
        f'{re.sub(r"(?:[.]0)+$", "", platform["version"])}'
        for platform in manifest.get("platforms") or []
    ]
    if not named:
        sys.exit("pages.py: Package.swift names no platform, so the landing page can't say which systems kits need")
    return named[0] if len(named) == 1 else f'{", ".join(named[:-1])} and {named[-1]}'


def library_products(manifest: dict) -> set[str]:
    """The library products the package's manifest declares: the kits an app can link, and so the ones the landing
    page lists. Package.swift owns what ships; the map also has rows for kits made only for the package itself."""
    products = {
        product["name"] for product in manifest.get("products") or [] if "library" in (product.get("type") or {})
    }
    if not products:
        sys.exit("pages.py: Package.swift declares no library product, so the landing page would list no kit")
    return products


def readme_kits(readme: str) -> list[str]:
    """The kits the README's "## The kits" section lists: each item that starts with a name in bold."""
    section = readme.split("\n## The kits\n", 1)
    if len(section) < 2:
        sys.exit("pages.py: README.md has no '## The kits' section")
    return re.findall(r"^- \*\*([^*]+)\*\*", section[1].split("\n## ", 1)[0], re.M)


def page(title: str, description: str, stylesheet: str, body: str) -> str:
    """A whole HTML page."""
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta name="referrer" content="no-referrer">
<title>{html.escape(title)}</title>
<meta name="description" content="{html.escape(description)}">
<link rel="stylesheet" href="{stylesheet}">
</head>
<body>
{body}
</body>
</html>
"""


def landing(root: Path, site: Path, repo: str, commit: str, manifest: dict) -> None:
    """Writes index.html: every kit that `manifest` declares as a library product, by layer with its purpose, linked
    to its documentation where it's built, the platforms `manifest` declares, and the commit the site documents. A
    row of the map with no library product, such as the gallery the UI kit's tests draw, is left out, as is a layer
    with no kit left."""
    kits_md = (root / "docs/KITS.md").read_text(encoding="utf-8")
    readme = (root / "README.md").read_text(encoding="utf-8")
    lede = next(
        (para.strip() for para in readme.split("\n\n")[1:] if para.strip() and not para.startswith("#")),
        "",
    ).replace("\n", " ")
    layers = [row[0] for row in table_rows(kits_md, "Layers")]
    shipped = library_products(manifest)
    kits = [row for row in table_rows(kits_md, "The kits") if row[1] in shipped]
    missing = unlisted(built_kits(site), [row[1] for row in kits])
    if missing:
        sys.exit(
            "pages.py: documentation was built for kits docs/KITS.md doesn't list, so the landing page wouldn't "
            f"link them: {', '.join(missing)}"
        )
    products, listed = {row[1] for row in kits}, set(readme_kits(readme))
    if products != listed:
        sys.exit(
            "pages.py: README.md's list of kits and docs/KITS.md's map differ, so a reader of one never hears of a kit: "
            f"README.md leaves out {', '.join(sorted(products - listed)) or 'none'}; "
            f"docs/KITS.md leaves out {', '.join(sorted(listed - products)) or 'none'}"
        )
    sections = []
    built = 0
    for layer in layers:
        items = []
        for _, product, kit_layer, purpose, *_ in kits:
            if kit_layer != layer:
                continue
            folder = product.lower()
            documented = (site / folder / "documentation" / folder).is_dir()
            built += documented
            name = (
                f'<a href="{folder}/documentation/{folder}/">{html.escape(product)}</a>'
                if documented
                else f'{html.escape(product)} <span class="soon">coming</span>'
            )
            sentence = purpose[:1].upper() + purpose[1:]
            items.append(f'<li><h3>{name}</h3><p>{inline(sentence)}.</p></li>')
        if not items:
            continue
        anchor = layer.lower()
        sections.append(
            f'<section aria-labelledby="{anchor}"><h2 id="{anchor}">{html.escape(layer)}</h2>'
            f'<ul class="kits">{"".join(items)}</ul></section>'
        )
    gallery = (site / "gallery" / "index.html").is_file()
    links = [
        '<a href="gallery/">Component gallery</a>' if gallery else "",
        f'<a href="{html.escape(repo)}">Source on GitHub</a>',
        f'<a href="{html.escape(repo)}/blob/main/LICENSE">MIT licence</a>',
        f'<a href="{html.escape(repo)}/blob/main/docs/KITS.md">The kit map and rules</a>',
    ]
    body = f"""<header class="masthead">
<h1>NamusKit</h1>
<p class="lede">{inline(lede)}</p>
<nav aria-label="Site">{" ".join(link for link in links if link)}</nav>
</header>
<main>
<p>Each kit is its own library product in one Swift package, for {html.escape(platforms(manifest))} or later.
A kit imports only kits in its own layer or below. Built so far: {built} of the {len(kits)} kits; the others show
as coming.</p>
{"".join(sections)}
</main>
<footer><p>MIT licence. Built from <a href="{html.escape(repo)}">the repository</a> at
<a href="{html.escape(repo)}/tree/{html.escape(commit)}">{html.escape(commit)}</a> with DocC.</p></footer>"""
    (site / "index.html").write_text(
        page("NamusKit", lede, "site.css", body), encoding="utf-8"
    )


LEVELS = ["atoms", "molecules", "organisms", "templates", "pages"]


def gallery(site: Path, repo: str) -> None:
    """Writes gallery/index.html from gallery/gallery.json: every sample by level, switched by theme and appearance
    in CSS alone."""
    folder = site / "gallery"
    manifest = json.loads((folder / "gallery.json").read_text(encoding="utf-8"))
    themes = manifest["themes"]
    appearances = manifest["appearances"]
    images = {}
    for image in manifest["images"]:
        images.setdefault(image["sample"], []).append(image)

    def radios(group: str, legend: str, options: list[tuple[str, str]]) -> str:
        inputs = "".join(
            f'<input type="radio" name="{group}" id="{group}-{value}" value="{value}"{" checked" if index == 0 else ""}>'
            f'<label for="{group}-{value}">{html.escape(label)}</label>'
            for index, (value, label) in enumerate(options)
        )
        return f'<fieldset><legend>{legend}</legend>{inputs}</fieldset>'

    controls = radios("theme", "Theme", [(theme, words(theme)) for theme in themes]) + radios(
        "appearance",
        "Appearance",
        [("auto", "As this device")] + [(appearance, words(appearance)) for appearance in appearances],
    )

    # Which images show: one rule for each theme and appearance, and the device's own appearance under "auto".
    rules = []
    for theme in themes:
        for appearance in appearances:
            shown = f'.shot[data-theme="{theme}"][data-appearance="{appearance}"]'
            chosen = f'body:has(#theme-{theme}:checked)'
            rules.append(f'{chosen}:has(#appearance-{appearance}:checked) {shown} {{ display: block; }}')
            media = "dark" if appearance == "dark" else "light"
            rules.append(
                f'@media (prefers-color-scheme: {media}) {{ {chosen}:has(#appearance-auto:checked) {shown} '
                f'{{ display: block; }} }}'
            )
    rules.append(
        f'@supports not selector(:has(a)) {{ .shot[data-theme="{themes[0]}"][data-appearance="{appearances[0]}"] '
        f'{{ display: block; }} fieldset {{ display: none; }} }}'
    )
    rules.append('body:has(#appearance-dark:checked) { color-scheme: dark; }')
    rules.append('body:has(#appearance-light:checked) { color-scheme: light; }')

    sections = []
    nav = []
    for level in LEVELS:
        samples = [sample for sample in manifest["samples"] if sample["level"] == level]
        nav.append(f'<a href="#{level}">{level.capitalize()} ({len(samples)})</a>')
        if not samples:
            sections.append(
                f'<section aria-labelledby="{level}"><h2 id="{level}">{level.capitalize()}</h2>'
                f'<p class="empty">None yet: they show here as the level is built.</p></section>'
            )
            continue
        figures = []
        for sample in samples:
            spoken = sample.get("spoken")
            alt = f'{sample["name"]}: {spoken}' if spoken else sample["name"]
            shots = "".join(
                f'<img class="shot" data-theme="{html.escape(image["theme"])}" '
                f'data-appearance="{html.escape(image["appearance"])}" src="{html.escape(image["file"])}" '
                f'width="{image["width"]}" height="{image["height"]}" loading="lazy" decoding="async" '
                f'alt="{html.escape(alt)}">'
                for image in images.get(sample["id"], [])
            )
            heard = f'<p class="heard">Words: {html.escape(spoken)}</p>' if spoken else ""
            figures.append(
                f'<li><figure>{shots}<figcaption><span class="name">{html.escape(sample["name"])}</span>'
                f'{heard}</figcaption></figure></li>'
            )
        sections.append(
            f'<section aria-labelledby="{level}"><h2 id="{level}">{level.capitalize()}</h2>'
            f'<ul class="grid">{"".join(figures)}</ul></section>'
        )

    body = f"""<header class="masthead">
<p class="crumbs"><a href="../">NamusKit</a></p>
<h1>Component gallery</h1>
<p class="lede">Every public NamusKitUI component, in each built-in theme, light and dark.</p>
<p>The kit's own tests draw these images from the list of samples they check, so the gallery shows exactly what the
tests cover. Liquid Glass can't be drawn off screen, so glass surfaces show here as Reduce Transparency draws them.
Each image's description, shown under it, is the words the sample puts in it and the labels its components give
VoiceOver.</p>
<form class="switches" aria-label="What the gallery shows">{controls}</form>
<nav aria-label="Levels">{" ".join(nav)}</nav>
</header>
<main>
{"".join(sections)}
</main>
<footer><p>MIT licence. <a href="{html.escape(repo)}">Source on GitHub</a>.</p></footer>"""
    style = "<style>\n" + "\n".join(rules) + "\n</style>"
    text = page(
        "Component gallery · NamusKit",
        "Every public NamusKitUI component in every built-in theme, light and dark.",
        "../site.css",
        body,
    ).replace("</head>", style + "\n</head>")
    (folder / "index.html").write_text(text, encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True, help="the package's root folder")
    parser.add_argument("--site", type=Path, required=True, help="the website's folder")
    parser.add_argument("--repo", required=True, help="the repository's web address")
    parser.add_argument("--commit", required=True, help="the commit the site is built from")
    parser.add_argument(
        "--manifest", type=Path, required=True, help="the package's manifest, as `swift package dump-package` writes it"
    )
    arguments = parser.parse_args()
    manifest = json.loads(arguments.manifest.read_text(encoding="utf-8"))
    shutil.copyfile(HERE / "site.css", arguments.site / "site.css")
    if (arguments.site / "gallery" / "gallery.json").is_file():
        gallery(arguments.site, arguments.repo)
    landing(arguments.root, arguments.site, arguments.repo, arguments.commit, manifest)


if __name__ == "__main__":
    main()
