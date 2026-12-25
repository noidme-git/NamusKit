package detect_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// email is a screen of email addresses, with the at sign spelled out in English or Hindi.
const email = `{"v": 1, "detectors": [{"id": "email", "type": "email", "class": "contact",
  "spelledForms": ["ats.en", "ats.hi"]}], "lists": {"ats.en": ["at", "at the rate"], "ats.hi": ["एट"]}}`

// An email detector finds a name, an at sign and a domain of two labels or more whose last is two letters or more,
// with spaces on either side of the at sign, or the at sign spelled out from its lists, standing apart from the name
// and the domain.
func TestEmail(t *testing.T) {
	tests := []struct {
		name, document, text string
		want                 []string
	}{
		{"an address", email, "write to name@example.com.", []string{"email/contact @9-25"}},
		{"spaces on either side of the at sign", email, "name @ example.com", []string{"email/contact @0-18"}},
		{"a name with dots, a plus and a subdomain", email, "first.last+tag@mail.example.com",
			[]string{"email/contact @0-31"}},
		{"the dots a name starts with left out", email, "..name@example.com", []string{"email/contact @2-18"}},
		{"in capitals", email, "NAME@EXAMPLE.COM", []string{"email/contact @0-16"}},
		{"a name in any script", email, "नाम@example.com", []string{"email/contact @0-21"}},
		{"a domain of one label", email, "name@localhost", nil},
		{"a domain whose last label isn't letters", email, "name@example.c0m and name@1.2", nil},
		{"a domain whose last label is one letter", email, "name@example.c", nil},
		{"no name", email, "@example.com", nil},
		{"two at signs", email, "name@@example.com", nil},
		{"the at sign spelled out", email, "name at example.com", []string{"email/contact @0-19"}},
		{"the at sign spelled out in brackets", email, "name (at) example.com", []string{"email/contact @0-21"}},
		{"the at sign spelled out in three words", email, "name at the rate example.com",
			[]string{"email/contact @0-28"}},
		{"the at sign spelled out in Hindi", email, "name एट example.com", []string{"email/contact @0-23"}},
		{"an at inside a name isn't an at sign", email, "stay-at-home.test", nil},
		{"a spelled-out at sign with no name", email, "at example.com", nil},
		{"a spelled-out at sign with no domain", email, "name at example and name at", nil},
		{"a spelled-out at sign isn't looked for without its lists", `{"v": 1, "detectors": [{"id": "e",
  "type": "email", "class": "c"}]}`, "name at example.com", nil},
		{"an address and its domain, found by two detectors", contactDetails, "write to name@example.com.",
			[]string{"email/contact @9-25", "links/contact @14-25"}},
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
