package cases_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// ticketNumbers are raw case IDs and their ticket numbers, worked out apart from this package: "R-", then the first
// 60 bits of SHA-256 over the ID's UTF-8, in Crockford's base32, in three groups of four. The reporter's device
// gives the first four the same numbers.
var ticketNumbers = []struct{ id, number string }{
	{"a", "R-SABR-24PA-3EYW"},
	{"report-1", "R-HXPY-SYS5-60XV"},
	{strings.Repeat("a", 128), "R-D0VC-Y4XT-RG0E"},
	{"रिपोर्ट-1", "R-YKWE-SK0J-M50W"},
	{"case-2", "R-6GSN-SX1E-2H5A"},
	{"web:7f3a", "R-BXD1-EZ34-657A"},
}

func TestATicketNumberIsWorkedOutFromTheID(t *testing.T) {
	for _, example := range ticketNumbers {
		if got := cases.TicketNumberOf(example.id).String(); got != example.number {
			t.Errorf("TicketNumberOf(%q) = %s, want %s", example.id, got, example.number)
		}
	}
}

func TestATicketNumberReadsBackFromItsText(t *testing.T) {
	for _, example := range ticketNumbers {
		number := cases.TicketNumberOf(example.id)
		read, err := cases.ParseTicketNumber(number.String())
		if err != nil || read != number {
			t.Errorf("ParseTicketNumber(%s) = %v, %v; want %v", number, read, err, number)
		}
	}
}

func TestATicketNumberIsReadAsAPersonTypesIt(t *testing.T) {
	tests := []struct{ text, want string }{
		{"r-hxpy-sys5-60xv", "R-HXPY-SYS5-60XV"},
		{"RHXPYSYS560XV", "R-HXPY-SYS5-60XV"},
		{"R--HXPY-SYS5-60XV-", "R-HXPY-SYS5-60XV"},
		{"R-ILil-OoO0-abcd", "R-1111-0000-ABCD"},
		{"R-0000-0000-0000", "R-0000-0000-0000"},
		{"R-ZZZZ-ZZZZ-ZZZZ", "R-ZZZZ-ZZZZ-ZZZZ"},
	}
	for _, test := range tests {
		number, err := cases.ParseTicketNumber(test.text)
		if err != nil || number.String() != test.want {
			t.Errorf("ParseTicketNumber(%q) = %v, %v; want %s", test.text, number, err, test.want)
		}
	}
}

func TestTextThatIsntATicketNumberIsRefused(t *testing.T) {
	for _, text := range []string{
		"", "R", "R-", "R-HXPY-SYS5-60X", "R-HXPY-SYS5-60XVV", "R-HXPY-SYS5-60XU", "R-HXPY-SYS5-60X*",
		"HXPY-SYS5-60XV", "T-HXPY-SYS5-60XV", "R-HXPY SYS5 60XV", "R-٣XPY-SYS5-60XV", " R-HXPY-SYS5-60XV",
		"R-HXPY-SYS5-60XV\n",
	} {
		if number, err := cases.ParseTicketNumber(text); !errors.Is(err, cases.NotATicketNumber) {
			t.Errorf("ParseTicketNumber(%q) = %v, %v; want NotATicketNumber", text, number, err)
		}
	}
}
