"""Writes Sources/NamusSyntax/Atoms/UnicodeTables.swift: the Unicode 16.0.0 data that NFC needs (spec 4.4).

Run it with a Python whose unicodedata is Unicode 16.0.0, such as Python 3.14:

    python3.14 -I Tools/namus/Scripts/unicode-tables.py > Tools/namus/Sources/NamusSyntax/Atoms/UnicodeTables.swift

With `samples`, it writes instead Tests/NamusSyntaxTests/Molecules/NormalizationSamples.swift: random sequences and
their NFC form as this Python gives it, the oracle the tests check the Swift code against:

    python3.14 -I Tools/namus/Scripts/unicode-tables.py samples \
        > Tools/namus/Tests/NamusSyntaxTests/Molecules/NormalizationSamples.swift
"""

import sys
import unicodedata

VERSION = "16.0.0"
# The swiftlint rules a generated table breaks by its nature: it is one long type in one long file.
LINT_RULES = "file_length type_body_length"
HANGUL = range(0xAC00, 0xAC00 + 11172)


def samples():
    """Random sequences that lean on what NFC does: marks of every class, characters that decompose, the pairs
    that compose, Hangul syllables and jamo."""
    import random
    rng = random.Random(16)
    points = [p for p in range(0x110000) if not 0xD800 <= p <= 0xDFFF]
    marks = [p for p in points if unicodedata.combining(chr(p))]
    decomposing = [p for p in points if unicodedata.normalize("NFD", chr(p)) != chr(p)]
    pool = (rng.sample(marks, 120) + rng.sample(decomposing, 240)
            + [0x41, 0x61, 0x65, 0x3D, 0x3C, 0x1100, 0x1161, 0x11A8, 0x11C2, 0xAC00, 0xAC01, 0xD7A3,
               0xF71, 0xF72, 0xF73, 0xF75, 0xF80, 0xF81, 0xBC6, 0xBBE, 0xBD7, 0x915, 0x93C, 0x958, 0x1ADD])
    lines = []
    for _ in range(1500):
        text = "".join(chr(rng.choice(pool)) for _ in range(rng.randint(1, 6)))
        nfc = unicodedata.normalize("NFC", text)
        lines.append(" ".join(f"{ord(c):04X}" for c in text) + ">" + " ".join(f"{ord(c):04X}" for c in nfc))
    out = sys.stdout
    out.write(f"// swiftlint:disable {LINT_RULES}\n")
    out.write("// Written by Tools/namus/Scripts/unicode-tables.py samples, from the Unicode Character Database\n")
    out.write("// 16.0.0. Don't edit it: run the script again.\n\n")
    out.write("/// Random sequences and their NFC form under Unicode 16.0.0: `input>nfc`, each a list of hexadecimal code\n")
    out.write("/// points; entries end with `;`.\n")
    out.write("enum NormalizationSamples {\n")
    out.write('    static let all = """\n')
    width, line, rows = 110, "", []
    for entry in lines:
        if line and len(line) + len(entry) + 1 > width:
            rows.append(line)
            line = ""
        line += entry + ";"
    rows.append(line)
    out.write("\n".join("        " + r for r in rows) + "\n")
    out.write('        """\n')
    out.write("}\n\n")
    out.write(f"// swiftlint:enable {LINT_RULES}\n")


def main():
    if unicodedata.unidata_version != VERSION:
        sys.exit(f"This Python has Unicode {unicodedata.unidata_version}; the spec pins {VERSION}.")
    if sys.argv[1:] == ["samples"]:
        samples()
        return
    points = [p for p in range(0x110000) if not 0xD800 <= p <= 0xDFFF]

    runs = []
    for point in points:
        value = unicodedata.combining(chr(point))
        if value == 0:
            continue
        if runs and runs[-1][1] == point - 1 and runs[-1][2] == value:
            runs[-1][1] = point
        else:
            runs.append([point, point, value])

    decompositions = []
    compositions = []
    for point in points:
        if point in HANGUL:
            continue
        full = unicodedata.normalize("NFD", chr(point))
        if full != chr(point):
            decompositions.append((point, [ord(c) for c in full]))
        mapping = unicodedata.decomposition(chr(point))
        if mapping and not mapping.startswith("<"):
            parts = [int(p, 16) for p in mapping.split()]
            if len(parts) == 2 and unicodedata.normalize("NFC", chr(point)) == chr(point):
                compositions.append((parts[0], parts[1], point))

    def hex_(p):
        return f"{p:04X}"

    def chunked(items, width=110):
        lines, line = [], ""
        for item in items:
            if line and len(line) + len(item) + 1 > width:
                lines.append(line)
                line = ""
            line += item + ";"
        if line:
            lines.append(line)
        return "\n".join("        " + l for l in lines)

    out = sys.stdout
    out.write(f"// swiftlint:disable {LINT_RULES}\n")
    out.write("// Written by Tools/namus/Scripts/unicode-tables.py from the Unicode Character Database 16.0.0. Don't edit\n")
    out.write("// it: run the script again.\n\n")
    out.write("/// The Unicode 16.0.0 data that Normalization Form C needs (spec 4.4), each table as text that\n")
    out.write("/// ``Normalization`` reads once: entries end with `;`, numbers are hexadecimal.\n")
    out.write("enum UnicodeTables {\n")
    out.write("    /// Runs of code points with a non-zero canonical combining class: `first last class`.\n")
    out.write('    static let combiningClasses = """\n')
    out.write(chunked(f"{hex_(a)} {hex_(b)} {v:X}" for a, b, v in runs) + "\n")
    out.write('        """\n\n')
    out.write("    /// Each code point's full canonical decomposition, Hangul syllables aside: `code point` then the\n")
    out.write("    /// code points it decomposes to.\n")
    out.write('    static let decompositions = """\n')
    out.write(chunked(" ".join([hex_(p)] + [hex_(c) for c in d]) for p, d in decompositions) + "\n")
    out.write('        """\n\n')
    out.write("    /// The primary composites, Hangul syllables aside: `first second composite`.\n")
    out.write('    static let compositions = """\n')
    out.write(chunked(f"{hex_(a)} {hex_(b)} {hex_(c)}" for a, b, c in compositions) + "\n")
    out.write('        """\n')
    out.write("}\n\n")
    out.write(f"// swiftlint:enable {LINT_RULES}\n")


main()
