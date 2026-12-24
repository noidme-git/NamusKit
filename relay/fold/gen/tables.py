"""Writes relay/fold/tables.go: what the fold and the tokens read of each code point, from the Unicode Character
Database 17.0.0, the version of the kit's own fold vectors.

Run it from the repository's root with a Python whose unicodedata is Unicode 17.0.0, such as Python 3.15, and give it
the database's emoji/emoji-data.txt of the same version, the one file it reads that unicodedata doesn't hold:

    python3.15 -I relay/fold/gen/tables.py path/to/emoji-data.txt > relay/fold/tables.go

The same data makes the same file, so a change to tables.go is a change in Unicode. Each table is a constant string of
lowercase hex digits, fixed-width records in code point order that the fold searches where they are:

- propertyRuns: runs of code points that share their properties, each a record of 10 digits: the run's first code
  point (6 digits) and its properties (4 digits; the bits are the ones props.go reads). The runs start at U+0000 and
  each lasts until the next.
- caseRanges: code points that fold to one other, each a record of 19 digits: the first and last code point (6 digits
  each), the distance to the folded one (6 digits, two's complement), and the step between code points (1 digit).
- caseExpansions: code points that fold to two or three, each a record of 24 digits: the code point and the three it
  folds to, 000000 for none.
"""

import sys
import unicodedata

VERSION = "17.0.0"
EMOJI_VERSION = "17.0"
LAST = 0x10FFFF

# The classes props.go tells apart, from the general category.
CLASSES = {
    "Lu": 1, "Ll": 1, "Lt": 1, "Lm": 1, "Lo": 1,  # letters
    "Nd": 2,  # decimal digits
    "Nl": 3, "No": 3, "Co": 3,  # other parts of words: letter numbers, other numbers, private use
    "Mn": 4, "Mc": 4,  # marks
    "Me": 5,  # enclosing marks
    "Cf": 6,  # format characters
    "Cc": 7, "Zs": 7, "Zl": 7, "Zp": 7,  # controls and spaces
}
# The Grapheme_Cluster_Break values the segmentation reads; the Hangul ones read as Other, as do the rest.
BREAKS = {"CR": 1, "LF": 2, "Control": 3, "Extend": 4, "ZWJ": 5, "Regional_Indicator": 6, "Prepend": 7,
          "SpacingMark": 8}
EMOJI_BIT = 1 << 8
PICTOGRAPHIC_BIT = 1 << 9
VARIATION_SELECTOR_BIT = 1 << 10
# The Indic_Conjunct_Break values, from bit 11.
CONJUNCTS = {"Consonant": 1, "Extend": 2, "Linker": 3}
CONJUNCT_SHIFT = 11

# The variation selectors, which the names below must give exactly.
VARIATION_SELECTORS = set(range(0x180B, 0x180E)) | {0x180F} | set(range(0xFE00, 0xFE10)) | set(range(0xE0100, 0xE01F0))
# The Cyrillic letter forms the kit's fold leaves as they are, though Unicode folds them to plain letters.
UNFOLDED = set(range(0x1C80, 0x1C89))


def emoji_code_points(path):
    """The code points with the Emoji property, from emoji-data.txt, after checking its version."""
    try:
        with open(path, encoding="utf-8") as data:
            text = data.read()
    except OSError as error:
        sys.exit("can't read %s: %s" % (path, error.strerror))
    if "# Version: " + EMOJI_VERSION + "\n" not in text:
        sys.exit(path + " isn't emoji-data.txt " + EMOJI_VERSION)
    points = set()
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        span, prop = (part.strip() for part in line.split(";"))
        if prop != "Emoji":
            continue
        first, _, last = span.partition("..")
        points.update(range(int(first, 16), int(last or first, 16) + 1))
    return points


def is_surrogate(point):
    return 0xD800 <= point <= 0xDFFF


def properties(point, emoji):
    char = chr(point)
    value = CLASSES.get(unicodedata.category(char), 0)
    value |= BREAKS.get(unicodedata.grapheme_cluster_break(char), 0) << 4
    value |= CONJUNCTS.get(unicodedata.indic_conjunct_break(char), 0) << CONJUNCT_SHIFT
    if point in emoji:
        value |= EMOJI_BIT
    if unicodedata.extended_pictographic(char):
        value |= PICTOGRAPHIC_BIT
    if "VARIATION SELECTOR" in unicodedata.name(char, ""):
        value |= VARIATION_SELECTOR_BIT
    return value


def property_runs(emoji):
    runs = []
    for point in range(LAST + 1):
        value = properties(point, emoji)
        if not runs or runs[-1][1] != value:
            runs.append((point, value))
    selectors = {p for p in range(LAST + 1) if not is_surrogate(p) and properties(p, emoji) & VARIATION_SELECTOR_BIT}
    if selectors != VARIATION_SELECTORS:
        sys.exit("the names give other variation selectors")
    # A digit's value is its distance from its run's start, modulo 10: each run of digits starts at a zero.
    for index, (first, value) in enumerate(runs):
        if value & 0xF != CLASSES["Nd"]:
            continue
        end = runs[index + 1][0] if index + 1 < len(runs) else LAST + 1
        for point in range(first, end):
            if unicodedata.decimal(chr(point)) != (point - first) % 10:
                sys.exit("U+%04X's value isn't its distance from its run's start" % point)
    return runs


def case_folding(char):
    """The kit's case folding of one character: Unicode's full case folding, toward lower case where Unicode folds to
    a capital, and none for the letter forms in UNFOLDED."""
    if ord(char) in UNFOLDED:
        return char
    folded = char.casefold()
    if any(unicodedata.category(c) == "Lu" for c in folded):
        folded = char.lower()
    return folded


def case_tables():
    ranges, expansions = [], []
    for point in range(LAST + 1):
        if is_surrogate(point):
            continue
        folded = case_folding(chr(point))
        if folded == chr(point):
            continue
        if len(folded) > 1:
            if len(folded) > 3:
                sys.exit("U+%04X folds to more than three" % point)
            expansions.append((point, [ord(c) for c in folded]))
            continue
        delta = ord(folded) - point
        if ranges:
            first, last, last_delta, step = ranges[-1]
            gap = point - last
            if last_delta == delta and gap in (1, 2) and step in (0, gap):
                ranges[-1] = (first, point, delta, gap)
                continue
        ranges.append((point, point, delta, 0))
    return [(first, last, delta, step or 1) for first, last, delta, step in ranges], expansions


def hex_string(name, records, per_line):
    lines = ["".join(records[at:at + per_line]) for at in range(0, len(records), per_line)]
    body = " +\n\t".join('"%s"' % line for line in lines)
    return 'const %s = "" +\n\t%s\n' % (name, body)


def main():
    if unicodedata.unidata_version != VERSION:
        sys.exit("this Python's unicodedata is Unicode %s, not %s" % (unicodedata.unidata_version, VERSION))
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    runs = property_runs(emoji_code_points(sys.argv[1]))
    ranges, expansions = case_tables()
    out = sys.stdout
    out.write("// Code generated by relay/fold/gen/tables.py from the Unicode Character Database %s; "
              "DO NOT EDIT.\n" % VERSION)
    out.write("// The data is Unicode's, under the Unicode License v3, whose notice is in THIRD-PARTY-NOTICES.md.\n\n")
    out.write("package fold\n\n")
    out.write("// unicodeVersion is the version of the Unicode Character Database the tables come from.\n")
    out.write('const unicodeVersion = "%s"\n\n' % VERSION)
    out.write("// propertyRuns holds each run of code points that share their properties: its first code point, then "
              "its\n// properties.\n")
    out.write(hex_string("propertyRuns", ["%06x%04x" % run for run in runs], 10))
    out.write("\n// caseRanges holds the code points that fold to one other: the first and last, the distance to the "
              "folded\n// one, and the step between them.\n")
    out.write(hex_string("caseRanges", ["%06x%06x%06x%x" % (first, last, delta & 0xFFFFFF, step)
                                        for first, last, delta, step in ranges], 5))
    out.write("\n// caseExpansions holds the code points that fold to two or three, with the ones they fold to.\n")
    out.write(hex_string("caseExpansions", ["%06x" % point + "".join("%06x" % c for c in (folded + [0, 0])[:3])
                                            for point, folded in expansions], 4))


main()
