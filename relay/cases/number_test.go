package cases_test

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/testkit"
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
		testkit.CheckSeeds(t, "FuzzParseTicketNumber", []byte(number.String()))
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
		testkit.CheckSeeds(t, "FuzzParseTicketNumber", []byte(test.text))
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
		testkit.CheckSeeds(t, "FuzzParseTicketNumber", []byte(text))
		if number, err := cases.ParseTicketNumber(text); !errors.Is(err, cases.NotATicketNumber) {
			t.Errorf("ParseTicketNumber(%q) = %v, %v; want NotATicketNumber", text, number, err)
		}
	}
}

func TestATicketNumberIsWrittenAsItsText(t *testing.T) {
	for _, example := range ticketNumbers {
		number := cases.TicketNumberOf(example.id)
		written, err := json.Marshal(number)
		if want := `"` + example.number + `"`; err != nil || string(written) != want {
			t.Errorf("Marshal(%s) = %s, %v; want %s", example.number, written, err, want)
		}
		var read cases.TicketNumber
		if err := json.Unmarshal(written, &read); err != nil || read != number {
			t.Errorf("Unmarshal(%s) = %v, %v; want %v", written, read, err, number)
		}
	}
}

func TestATicketNumberIsReadAsTextOnlyAsItIsWritten(t *testing.T) {
	// What a person may type is ParseTicketNumber's to read; text a program wrote is read only as it's written.
	for _, text := range []string{
		"", "r-hxpy-sys5-60xv", "RHXPYSYS560XV", "R--HXPY-SYS5-60XV-", "R-HXPY-SYS5-6OXV", "R-HXPY-SYS5-60XU",
		" R-HXPY-SYS5-60XV",
	} {
		testkit.CheckSeeds(t, "FuzzParseTicketNumber", []byte(text))
		var read cases.TicketNumber
		if err := json.Unmarshal([]byte(`"`+text+`"`), &read); !errors.Is(err, cases.NotATicketNumber) {
			t.Errorf("Unmarshal(%q) = %v, %v; want NotATicketNumber", text, read, err)
		}
	}
	for _, raw := range []string{`{}`, `12`} {
		testkit.CheckSeeds(t, "FuzzParseTicketNumber", []byte(raw))
		var read cases.TicketNumber
		if err := json.Unmarshal([]byte(raw), &read); err == nil {
			t.Errorf("Unmarshal(%s) = %v; want a refusal", raw, read)
		}
	}
}
