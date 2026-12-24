package fold

import (
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"

	"golang.org/x/text/unicode/norm"
)

// The tables say what Unicode 17.0.0 says of a few code points of each class the fold and the tokens tell apart.
func TestPropertiesOfEachClass(t *testing.T) {
	tests := []struct {
		name string
		r    rune
		want properties
	}{
		{"an ASCII letter", 'A', properties{class: classLetter}},
		{"a Devanagari consonant", 'क', properties{class: classLetter, conjunct: conjunctConsonant}},
		{"a Myanmar consonant", 0x1000, properties{class: classLetter, conjunct: conjunctConsonant}},
		{"a Khmer consonant", 0x1780, properties{class: classLetter, conjunct: conjunctConsonant}},
		{"a letter that became Lo in 17.0", 0x0295, properties{class: classLetter}},
		{"a Han ideograph", '山', properties{class: classLetter}},
		{"a Thai vowel that joins the letter before it", 0x0E33,
			properties{class: classLetter, breaks: breakSpacingMark}},
		{"an ASCII digit, an emoji for keycaps", '7', properties{class: classDigit, digit: 7, emoji: true}},
		{"a Devanagari digit", '१', properties{class: classDigit, digit: 1}},
		{"a mathematical digit", 0x1D7D1, properties{class: classDigit, digit: 3}},
		{"a fullwidth digit", 0xFF19, properties{class: classDigit, digit: 9}},
		{"a letter number", 'Ⅻ', properties{class: classWordPart}},
		{"a superscript digit", '²', properties{class: classWordPart}},
		{"a private use character", 0xE000, properties{class: classWordPart}},
		{"a nukta", 0x093C, properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend}},
		{"a combining acute", 0x0301, properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend}},
		{"a Devanagari vowel sign", 0x0941, properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend}},
		{"the Devanagari virama", 0x094D, properties{class: classMark, breaks: breakExtend, conjunct: conjunctLinker}},
		{"the Bengali virama", 0x09CD, properties{class: classMark, breaks: breakExtend, conjunct: conjunctLinker}},
		{"the Myanmar virama", 0x1039, properties{class: classMark, breaks: breakExtend, conjunct: conjunctLinker}},
		{"the Khmer coeng", 0x17D2, properties{class: classMark, breaks: breakExtend, conjunct: conjunctLinker}},
		{"a spacing vowel sign", 0x0903, properties{class: classMark, breaks: breakSpacingMark}},
		{"a vowel sign that extends", 0x0BBE, properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend}},
		{"a variation selector", 0xFE0F,
			properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend, variationSelector: true}},
		{"a supplementary variation selector", 0xE0100,
			properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend, variationSelector: true}},
		{"a Mongolian variation selector", 0x180B,
			properties{class: classMark, breaks: breakExtend, conjunct: conjunctExtend, variationSelector: true}},
		{"the keycap", 0x20E3,
			properties{class: classEnclosingMark, breaks: breakExtend, conjunct: conjunctExtend, emoji: false}},
		{"the zero-width joiner", 0x200D, properties{class: classFormat, breaks: breakZWJ, conjunct: conjunctExtend}},
		{"the zero-width non-joiner", 0x200C, properties{class: classFormat, breaks: breakExtend}},
		{"the zero-width space", 0x200B, properties{class: classFormat, breaks: breakControl}},
		{"a soft hyphen", 0x00AD, properties{class: classFormat, breaks: breakControl}},
		{"the Arabic number sign", 0x0600, properties{class: classFormat, breaks: breakPrepend}},
		{"a tag letter", 0xE0067, properties{class: classFormat, breaks: breakExtend, conjunct: conjunctExtend}},
		{"a skin tone", 0x1F3FD,
			properties{class: classOther, breaks: breakExtend, conjunct: conjunctExtend, emoji: true, pictographic: false}},
		{"a regional indicator", 0x1F1EE, properties{class: classOther, breaks: breakRegionalIndicator, emoji: true}},
		{"an emoji", 0x1F389, properties{class: classOther, emoji: true, pictographic: true}},
		{"an emoji new in 17.0", 0x1F6D8, properties{class: classOther, emoji: true, pictographic: true}},
		{"the copyright sign", 0x00A9, properties{class: classOther, emoji: true, pictographic: true}},
		{"a pictograph that 17.0 no longer counts", 0x2701, properties{class: classOther}},
		{"a carriage return", '\r', properties{class: classSpace, breaks: breakCR}},
		{"a line feed", '\n', properties{class: classSpace, breaks: breakLF}},
		{"a control character", 0x0007, properties{class: classSpace, breaks: breakControl}},
		{"a space", ' ', properties{class: classSpace}},
		{"the ideographic space", 0x3000, properties{class: classSpace}},
		{"the line separator", 0x2028, properties{class: classSpace, breaks: breakControl}},
		{"punctuation", '!', properties{class: classOther}},
		{"an unassigned code point", 0x0378, properties{class: classOther}},
		{"the last code point", 0x10FFFF, properties{class: classOther}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := propertiesOf(test.r); got != test.want {
				t.Errorf("propertiesOf(%U) = %+v, want %+v", test.r, got, test.want)
			}
		})
	}
}

// The case folding is the kit's: Unicode's full case folding, toward lower case where Unicode folds to a capital
// (Cherokee's letters), and none for the Cyrillic letter forms U+1C80 to U+1C88.
func TestCaseFolding(t *testing.T) {
	tests := []struct {
		name string
		r    rune
		want string
	}{
		{"an ASCII capital", 'A', "a"},
		{"a lowercase letter", 'a', ""},
		{"sharp s", 'ß', "ss"},
		{"capital sharp s", 'ẞ', "ss"},
		{"final sigma", 'ς', "σ"},
		{"a titlecase digraph", 'ǅ', "ǆ"},
		{"the ohm sign", 'Ω', "ω"},
		{"capital I with a dot", 'İ', "i\u0307"},
		{"n after an apostrophe", 'ŉ', "ʼn"},
		{"a Greek letter with three parts", '\u0390', "\u03b9\u0308\u0301"},
		{"a Cherokee capital", 'Ꭰ', "ꭰ"},
		{"a Cherokee small letter", 'ꭰ', ""},
		{"a Cherokee small letter Unicode folds to a capital", 0x13F8, ""},
		{"a Cyrillic letter form", 0x1C80, ""},
		{"a Cyrillic capital new in 16.0", 0x1C89, "ᲊ"},
		{"a Deseret capital", 0x10400, "\U00010428"},
		{"an Adlam capital", 0x1E921, "\U0001E943"},
		{"a Georgian capital", 'Ⴀ', "ⴀ"},
		{"a digit", '7', ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, changed := caseFolded(test.r, nil)
			if changed != (test.want != "") || string(got) != test.want {
				t.Errorf("caseFolded(%U) = %q, %v; want %q", test.r, string(got), changed, test.want)
			}
		})
	}
}

// The tables are made from one version of Unicode, which the generated file names on its first line.
func TestTablesNameTheirUnicodeVersion(t *testing.T) {
	if unicodeVersion != "17.0.0" {
		t.Errorf("unicodeVersion = %q, want 17.0.0, the version the kit's fold vectors were made with", unicodeVersion)
	}
	data, err := readFileLines("tables.go")
	if err != nil {
		t.Fatal(err)
	}
	if want := "Unicode Character Database " + unicodeVersion; !strings.Contains(data[0], want) {
		t.Errorf("tables.go's first line %q doesn't name the %s", data[0], want)
	}
}

// The package's doc names both versions of its character data: the normalizer's, which follows Go's version, and the
// tables'. A new Go that moves the normalizer fails this until the doc says so.
func TestDocNamesItsUnicodeVersions(t *testing.T) {
	lines, err := readFileLines("doc.go")
	if err != nil {
		t.Fatal(err)
	}
	doc := strings.Join(lines, " ")
	for _, want := range []string{"its Unicode " + norm.Version + " tables", "Database " + unicodeVersion} {
		if !strings.Contains(strings.ReplaceAll(doc, "// ", ""), want) {
			t.Errorf("doc.go doesn't say %q", want)
		}
	}
}

// Every table is whole records of hex digits in code point order, and the runs of properties start at U+0000, so a
// lookup finds every code point's run.
func TestTablesAreWellFormed(t *testing.T) {
	tables := []struct {
		name  string
		table string
		width int
	}{
		{"propertyRuns", propertyRuns, propertyRecord},
		{"caseRanges", caseRanges, caseRangeRecord},
		{"caseExpansions", caseExpansions, caseExpansionRecord},
	}
	for _, table := range tables {
		t.Run(table.name, func(t *testing.T) {
			if len(table.table) == 0 || len(table.table)%table.width != 0 {
				t.Fatalf("%d hex digits isn't a whole number of %d-digit records", len(table.table), table.width)
			}
			if strings.Trim(table.table, "0123456789abcdef") != "" {
				t.Fatal("a digit other than lowercase hex")
			}
			var firsts []int64
			for at := 0; at < len(table.table); at += table.width {
				first, err := strconv.ParseInt(table.table[at:at+6], 16, 32)
				if err != nil {
					t.Fatal(err)
				}
				firsts = append(firsts, first)
			}
			if !slices.IsSorted(firsts) || len(slices.Compact(slices.Clone(firsts))) != len(firsts) {
				t.Error("the records aren't in strictly increasing code point order")
			}
			if table.name == "propertyRuns" && firsts[0] != 0 {
				t.Errorf("the first run starts at %U, not U+0000", rune(firsts[0]))
			}
		})
	}
}

// readFileLines reads a file of this package's folder, line by line.
func readFileLines(name string) ([]string, error) {
	data, err := os.ReadFile(name)
	if err != nil {
		return nil, err
	}
	return strings.Split(string(data), "\n"), nil
}
