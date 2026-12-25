package detect_test

import (
	"fmt"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// contactDetails is the text screen format article's default screen: runs of 8 digits or more with at most one
// character between two digits, links with a scheme and bare domains ending in com, net or org, and email addresses.
const contactDetails = `{"detectors":[{"class":"contact","id":"number","maxGap":1,"minRun":8,"type":"digits"},
{"class":"contact","id":"links","schemes":["http","https"],"tlds":["tlds"],"type":"links"},
{"class":"contact","id":"email","type":"email"}],"limits":{"maxFindings":100,"maxLength":20000},
"lists":{"tlds":["com","net","org"]},"v":1}`

// numbers is a screen of numbers: number words in English and Hindi and multipliers that count as digits, a phone
// number of ten digits starting with 5 after a made-up prefix, and numbers that pass Luhn's and Verhoeff's checks.
const numbers = `{"v": 1, "detectors": [
  {"id": "number", "type": "digits", "class": "contact", "numberWords": ["numbers.en", "numbers.hi"],
   "multipliers": ["multipliers.en"]},
  {"id": "mobile", "type": "digits", "class": "phone", "minRun": 10, "prefixes": ["0", "990"], "leading": [5]},
  {"id": "card", "type": "checkedNumber", "class": "payment-card", "length": 16, "checksum": "luhn"},
  {"id": "identity", "type": "checkedNumber", "class": "identity-number", "length": 12, "checksum": "verhoeff"}
], "lists": {
  "numbers.en": [{"text": "zero", "value": 0}, {"text": "two", "value": 2}, {"text": "three", "value": 3},
    {"text": "five", "value": 5}, {"text": "eight", "value": 8}, {"text": "nine", "value": 9}],
  "numbers.hi": [{"text": "एक", "value": 1}, {"text": "नौ", "value": 9}],
  "multipliers.en": [{"text": "double", "value": 2}, {"text": "triple", "value": 3}]
}}`

// mustRead reads a screen the test needs.
func mustRead(t *testing.T, document string) *detect.Screen {
	t.Helper()
	screen, err := detect.Read([]byte(document))
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	return screen
}

// describe writes findings as "detector/class field@start-end", with their spans in UTF-8 bytes.
func describe(findings []detect.Finding) []string {
	var described []string
	for _, f := range findings {
		described = append(described, fmt.Sprintf("%s/%s %s@%d-%d", f.Detector, f.Class, f.Field, f.Span.Start,
			f.Span.End))
	}
	return described
}

// A digits detector finds a run of digits in any script, with up to maxGap characters between two digits, however
// the text hides it: split by emoji, spaces, dots, brackets or joiners. A run of fewer than minRun digits isn't found.
func TestDigits(t *testing.T) {
	tests := []struct {
		name, document, text string
		want                 []string
	}{
		{"eight digits", contactDetails, "call 12345678 now", []string{"number/contact @5-13"}},
		{"seven digits aren't found", contactDetails, "call 1234567 now", nil},
		{"any first digit, and the sign before it left out", contactDetails, "+0 1234567",
			[]string{"number/contact @1-10"}},
		{"split by emoji", contactDetails, "1🙂2🙂3🙂45678", []string{"number/contact @0-20"}},
		{"split by a joined emoji, one character", contactDetails, "1👩\u200d👩\u200d👧2345678",
			[]string{"number/contact @0-26"}},
		{"split by zero-width joiners", contactDetails, "1\u200d2\u200d3\u200d4\u200d5\u200d6\u200d78",
			[]string{"number/contact @0-26"}},
		{"split by a zero-width space and a soft hyphen", contactDetails, "1234\u200b5\u00ad678",
			[]string{"number/contact @0-13"}},
		{"split by spaces", contactDetails, "1234 5678", []string{"number/contact @0-9"}},
		{"split by dots", contactDetails, "1.2.3.4.5.6.7.8", []string{"number/contact @0-15"}},
		{"split by brackets and a dash", contactDetails, "(1234)56-7.8", []string{"number/contact @1-12"}},
		{"Devanagari digits", contactDetails, "१२३४५६७८", []string{"number/contact @0-24"}},
		{"digits in mixed scripts", contactDetails, "௧௨ ४५ 5678", []string{"number/contact @0-18"}},
		{"fullwidth, circled and keycap digits", contactDetails, "１２③④5\ufe0f\u20e3678",
			[]string{"number/contact @0-22"}},
		{"a Han numeral and a dingbat digit", contactDetails, "五❶２３４５６７", []string{"number/contact @0-24"}},
		{"a digit inside a word counts", contactDetails, "id12345678", []string{"number/contact @2-10"}},
		{"a gap too wide", contactDetails, "1234 - 5678", nil},
		{"a bracket and a space between", contactDetails, "(1234) 5678", nil},
		{"a letter between", contactDetails, "1234a5678", nil},
		{"a gap of two characters where two are allowed", `{"v": 1, "detectors": [{"id": "n", "type": "digits",
  "class": "c", "maxGap": 2}]}`, "(1234) 5678", []string{"n/c @1-11"}},
		{"no gap where none is allowed", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "maxGap": 0}]}`, "1234 5678 12345678", []string{"n/c @10-18"}},
		{"number words", numbers, "nine eight 7 6 five 4 three two", []string{"number/contact @0-31"}},
		{"number words in Hindi", numbers, "नौ एक 234567", []string{"number/contact @0-20"}},
		{"number words folded", numbers, "NINE Eight 7 6 FIVE 4 three two", []string{"number/contact @0-31"}},
		{"a number word only as a whole word", numbers, "ninety 1234567", nil},
		{"multipliers", numbers, "double nine 123 triple 4", []string{"number/contact @0-24"}},
		{"a multiplier of a number word", numbers, "triple five 12345", []string{"number/contact @0-17"}},
		{"a multiplier with no digit after it", numbers, "double trouble 1234567", nil},
		{"a prefix and a leading digit", numbers, "+990 5123 456789",
			[]string{"number/contact @1-16", "mobile/phone @1-16"}},
		{"a short prefix", numbers, "0 5123456789", []string{"number/contact @0-12", "mobile/phone @0-12"}},
		{"a leading digit not listed", numbers, "4123 456789", []string{"number/contact @0-11"}},
		{"too few digits after the prefix", numbers, "990 512345678", []string{"number/contact @0-13"}},
		{"Luhn's check", numbers, "1234 5678 9012 3452",
			[]string{"number/contact @0-19", "card/payment-card @0-19"}},
		{"Luhn's check digit wrong", numbers, "1234 5678 9012 3453", []string{"number/contact @0-19"}},
		{"Verhoeff's check", numbers, "9753 1086 4207",
			[]string{"number/contact @0-14", "identity/identity-number @0-14"}},
		{"Verhoeff's check digit wrong", numbers, "9753 1086 4208", []string{"number/contact @0-14"}},
		{"Verhoeff's check by its standard permutation", numbers, "3141 5926 5351",
			[]string{"number/contact @0-14", "identity/identity-number @0-14"}},
		{"Verhoeff's check, not a table with two entries swapped", numbers, "3141 5926 5352",
			[]string{"number/contact @0-14"}},
		{"a checked number of another length", numbers, "1234 5678 9012 345", []string{"number/contact @0-18"}},
		{"a checked number reads no number words", numbers, "nine 234 5678 9012 3452",
			[]string{"number/contact @0-23"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := describe(mustRead(t, test.document).Find(nil, detect.Field{Text: test.text}).Findings)
			if !slices.Equal(got, test.want) {
				t.Errorf("Find(%+q) = %q, want %q", test.text, got, test.want)
			}
		})
	}
}

// A screen gives its findings in the order they start, those that start at one place in its detectors' order; it
// reads only a field's first maxLength characters, and gives at most maxFindings.
func TestFindingsInOrderAndWithinTheLimits(t *testing.T) {
	tests := []struct {
		name, document, text string
		want                 []string
	}{
		{"in the order they start", numbers, "5123456789 then 1234 5678 9012 3452",
			[]string{"number/contact @0-10", "mobile/phone @0-10", "number/contact @16-35",
				"card/payment-card @16-35"}},
		{"only the first findings", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}],
  "limits": {"maxFindings": 2}}`, "11111111, 22222222, 33333333", []string{"n/c @0-8", "n/c @10-18"}},
		{"only the first characters, a joined emoji counting one", `{"v": 1, "detectors": [{"id": "n",
  "type": "digits", "class": "c"}], "limits": {"maxLength": 12}}`, "👩\u200d👩\u200d👧 1234567890 87654321",
			[]string{"n/c @19-29"}},
		{"a run cut at the limit", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}],
  "limits": {"maxLength": 7}}`, "12345678", nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := describe(mustRead(t, test.document).Find(nil, detect.Field{Text: test.text}).Findings)
			if !slices.Equal(got, test.want) {
				t.Errorf("Find(%+q) = %q, want %q", test.text, got, test.want)
			}
		})
	}
}
