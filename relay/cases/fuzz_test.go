package cases_test

import (
	"encoding/json"
	"errors"
	"path"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParseCase reads any document as a case and holds ParseCase to what it promises: a refusal within strict's
// bounds (testkit.CheckRefusal), and the zero Case with it; and a case it takes, which its JSON, as MarshalJSON writes
// it, reads back as. Its seeds hold every case a unit table reads.
func FuzzParseCase(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(minimalCase))
	f.Fuzz(func(t *testing.T, raw []byte) {
		got, err := cases.ParseCase(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(got, cases.Case{}) {
				t.Errorf("refused a case, giving %+v", got)
			}
			return
		}
		written, err := json.Marshal(got)
		if err != nil {
			t.Fatalf("Marshal: %v", err)
		}
		if again, err := cases.ParseCase(written); err != nil || !reflect.DeepEqual(again, got) {
			t.Errorf("read %+v; written as %s, it reads back as %+v, %v", got, written, again, err)
		}
	})
}

// FuzzTable reads any document as a page's table of clocks, through strict, and holds Table and Clock to what they
// promise: a refusal within strict's bounds, and no table stored with it; and a table it takes, whose classes are 1
// to 128 bytes of UTF-8, and each of whose clocks promises an acknowledgement or a resolution, in a time above zero,
// with a warning, and a page, that comes before its shortest promise, and a page before the warning. Its seeds hold
// every table a unit table reads.
func FuzzTable(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"c": {"acknowledgeWithin": "1h", "resolveWithin": "3d", "warnBefore": "59m", "pageBefore": "1s"}}`))
	f.Fuzz(func(t *testing.T, raw []byte) {
		var table cases.Table
		err := strict.Decode(raw, &table)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if table != nil {
				t.Errorf("refused a table, storing %v", table)
			}
			return
		}
		for class, clock := range table {
			if len(class) == 0 || len(class) > 128 || !utf8.ValidString(class) {
				t.Errorf("took a clock for the class %q", class)
			}
			checkClock(t, class, clock)
		}
	})
}

// checkClock checks a clock a table took: it promises an acknowledgement or a resolution, each in a time above zero
// when given, and a warning or a page comes before its shortest promise, and a page before the warning.
func checkClock(t *testing.T, class string, clock cases.Clock) {
	t.Helper()
	var promises []time.Duration
	for _, within := range []time.Duration{clock.AcknowledgeWithin, clock.ResolveWithin} {
		if within != 0 {
			promises = append(promises, within)
		}
	}
	if len(promises) == 0 || slices.Min(promises) < 0 {
		t.Fatalf("took the clock of %q, which promises %v", class, promises)
	}
	shortest := slices.Min(promises)
	if clock.WarnBefore < 0 || clock.WarnBefore >= shortest || clock.PageBefore < 0 || clock.PageBefore >= shortest ||
		clock.WarnBefore != 0 && clock.PageBefore >= clock.WarnBefore {
		t.Errorf("took the clock of %q: %+v", class, clock)
	}
}

// FuzzParseRota reads any document as a page's rota, with the tests' one zone, and holds ParseRota to what it
// promises: a refusal within strict's bounds, and the zero Rota with it; and a question to the zone database only for
// a zone's name, which no path can climb out of the database's folder with: at most 64 bytes, not Local, relative,
// written as path.Clean writes it, and with no "." or ".." in it. Its seeds hold the sample rota and every rota a
// unit table reads.
func FuzzParseRota(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(sampleRota))
	f.Fuzz(func(t *testing.T, raw []byte) {
		known := zones(t)
		asked := func(name string) (*time.Location, error) {
			if len(name) > 64 || name == "Local" || path.IsAbs(name) || path.Clean(name) != name ||
				slices.ContainsFunc(strings.Split(name, "/"), func(part string) bool { return part == "." || part == ".." }) {
				t.Errorf("asked the zone database for %q", name)
			}
			return known(name)
		}
		rota, err := cases.ParseRota(raw, asked)
		testkit.CheckRefusal(t, err)
		if err != nil && !reflect.DeepEqual(rota, cases.Rota{}) {
			t.Errorf("refused a rota, giving one")
		}
	})
}

// FuzzParseTicketNumber reads any text as a ticket number a person typed, and holds ParseTicketNumber to its doc,
// apart from the code: it takes text of "R" or "r", then 12 symbols of Crockford's base32 in either case, any letter
// but U, with hyphens anywhere after the R, and no other; and a number it takes reads back from its String, which is
// R and three groups of four capitals, as the same number, and UnmarshalText takes only that String. Its seeds hold
// every text a unit table reads.
func FuzzParseTicketNumber(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte("R-HXPY-SYS5-60XV"))
	typed := regexp.MustCompile(`^[Rr]-*(?:[0-9A-TV-Za-tv-z]-*){12}$`)
	written := regexp.MustCompile(`^R(?:-[0-9A-HJKMNP-TV-Z]{4}){3}$`)
	f.Fuzz(func(t *testing.T, raw []byte) {
		text := string(raw)
		number, err := cases.ParseTicketNumber(text)
		if (err == nil) != typed.MatchString(text) || err != nil && !errors.Is(err, cases.NotATicketNumber) {
			t.Fatalf("ParseTicketNumber(%q) = %v, %v", text, number, err)
		}
		var unmarshalled cases.TicketNumber
		unmarshalErr := unmarshalled.UnmarshalText(raw)
		if err != nil {
			if unmarshalErr == nil {
				t.Errorf("UnmarshalText took %q, which ParseTicketNumber refuses", text)
			}
			return
		}
		again, err := cases.ParseTicketNumber(number.String())
		if !written.MatchString(number.String()) || err != nil || again != number {
			t.Errorf("read %q as %s, which reads back as %v, %v", text, number, again, err)
		}
		if (unmarshalErr == nil) != (text == number.String()) || unmarshalErr == nil && unmarshalled != number {
			t.Errorf("UnmarshalText(%q) = %v, %v; the number's text is %s", text, unmarshalled, unmarshalErr, number)
		}
	})
}
