package detect_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// Find reads each field alone; FindJoined reads the fields as one text, each after a line break, so a number split
// between two fields, such as a title and a description, is found, and given as one finding in each field it covers.
func TestFields(t *testing.T) {
	limited := `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}], "limits": {"maxLength": 4,
  "maxFindings": 3}}`
	tests := []struct {
		name     string
		document string
		joined   bool
		fields   []detect.Field
		want     []string
	}{
		{"a run split across two fields, read alone", contactDetails, false,
			[]detect.Field{{Name: "title", Text: "call 1234"}, {Name: "description", Text: "5678 now"}}, nil},
		{"a run split across two fields, joined", contactDetails, true,
			[]detect.Field{{Name: "title", Text: "call 1234"}, {Name: "description", Text: "5678 now"}},
			[]string{"number/contact title@5-9", "number/contact description@0-4"}},
		{"a field with nothing in it adds no line break", contactDetails, true,
			[]detect.Field{{Name: "title", Text: "call 1234"}, {Name: "summary"}, {Name: "description", Text: "5678"}},
			[]string{"number/contact title@5-9", "number/contact description@0-4"}},
		{"a run across three fields", contactDetails, true,
			[]detect.Field{{Name: "a", Text: "12"}, {Name: "b", Text: "3456"}, {Name: "c", Text: "78"}},
			[]string{"number/contact a@0-2", "number/contact b@0-4", "number/contact c@0-2"}},
		{"a run's part in a later field comes before what starts later in an earlier field", `{"v": 1,
  "detectors": [{"id": "n", "type": "digits", "class": "c"}, {"id": "w", "type": "words", "class": "l",
  "lists": ["words"]}], "lists": {"words": ["5678"]}}`, true,
			[]detect.Field{{Name: "title", Text: "1234 5678"}, {Name: "description", Text: "90"}},
			[]string{"n/c title@0-9", "n/c description@0-2", "w/l title@5-9"}},
		{"a space at a field's end and the line break are two separators", contactDetails, true,
			[]detect.Field{{Name: "title", Text: "call 1234 "}, {Name: "description", Text: "5678"}}, nil},
		{"findings in each field, alone", contactDetails, false,
			[]detect.Field{{Name: "title", Text: "mail 12345678"}, {Name: "description", Text: "or 87654321"}},
			[]string{"number/contact title@5-13", "number/contact description@3-11"}},
		{"findings in each field, joined", contactDetails, true,
			[]detect.Field{{Name: "title", Text: "mail 12345678"}, {Name: "description", Text: "or 87654321"}},
			[]string{"number/contact title@5-13", "number/contact description@3-11"}},
		{"each field read to its own limit, alone", limited, false,
			[]detect.Field{{Name: "a", Text: "1234 9999"}, {Name: "b", Text: "5678"}}, nil},
		{"each field cut to its own limit, then joined", limited, true,
			[]detect.Field{{Name: "a", Text: "1234 9999"}, {Name: "b", Text: "5678"}},
			[]string{"n/c a@0-4", "n/c b@0-4"}},
		{"at most maxFindings in all, alone", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}],
  "limits": {"maxFindings": 2}}`, false,
			[]detect.Field{{Name: "a", Text: "11111111"}, {Name: "b", Text: "22222222, 33333333"}},
			[]string{"n/c a@0-8", "n/c b@0-8"}},
		{"at most maxFindings in all, joined", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}],
  "limits": {"maxFindings": 2}}`, true,
			[]detect.Field{{Name: "a", Text: "1234"}, {Name: "b", Text: "5678, 22222222"}},
			[]string{"n/c a@0-4", "n/c b@0-4"}},
		{"no fields", contactDetails, true, nil, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			screen := mustRead(t, test.document)
			find := screen.Find
			if test.joined {
				find = screen.FindJoined
			}
			if got := describe(find(nil, test.fields...).Findings); !slices.Equal(got, test.want) {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// only keeps the findings of class in fields, or in every field when it names none.
func only(class string, fields ...string) detect.Keep {
	return func(found, field string) bool {
		return found == class && (len(fields) == 0 || slices.Contains(fields, field))
	}
}

// A screening is whole only when it left nothing out: it read every field to its end, a field of maxLength
// characters and no more, and gave every finding it kept, maxFindings of them and no more. A finding past the cap in
// the same field or in a later one, and a later field cut at maxLength, each leave something out, read alone or
// joined.
func TestAScreeningIsWholeOnlyWhenItLeftNothingOut(t *testing.T) {
	const (
		short  = `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}], "limits": {"maxLength": 4}}`
		capped = `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}], "limits": {"maxFindings": 2}}`
		both   = `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"}], "limits": {"maxLength": 9,
  "maxFindings": 1}}`
	)
	tests := []struct {
		name     string
		document string
		fields   []detect.Field
		given    int // how many findings either reading gives
		whole    bool
	}{
		{"every field read to its end, every finding given", contactDetails,
			[]detect.Field{{Name: "a", Text: "call 12345678"}, {Name: "b", Text: "a lamp"}}, 1, true},
		{"no fields", contactDetails, nil, 0, true},
		{"a field of maxLength characters", short, []detect.Field{{Name: "a", Text: "1234"}}, 0, true},
		{"a field one character longer", short, []detect.Field{{Name: "a", Text: "12345"}}, 0, false},
		{"a later field one character longer", short,
			[]detect.Field{{Name: "a", Text: "1234"}, {Name: "b", Text: "lamps"}}, 0, false},
		{"maxFindings found, and no more", capped,
			[]detect.Field{{Name: "a", Text: "11111111"}, {Name: "b", Text: "22222222"}}, 2, true},
		{"one more in the same field", capped, []detect.Field{{Name: "a", Text: "11111111, 22222222, 33333333"}}, 2,
			false},
		{"one more in a later field", capped, []detect.Field{{Name: "a", Text: "11111111"},
			{Name: "b", Text: "22222222"}, {Name: "c", Text: "a lamp"}, {Name: "d", Text: "33333333"}}, 2, false},
		{"the cap reached, then a field cut at maxLength", both,
			[]detect.Field{{Name: "a", Text: "11111111"}, {Name: "b", Text: "a lamp, used"}}, 1, false},
	}
	for _, test := range tests {
		screen := mustRead(t, test.document)
		for _, reading := range []struct {
			name string
			find func(detect.Keep, ...detect.Field) detect.Screening
		}{{"alone", screen.Find}, {"joined", screen.FindJoined}} {
			t.Run(test.name+", "+reading.name, func(t *testing.T) {
				got := reading.find(nil, test.fields...)
				if len(got.Findings) != test.given || got.Whole != test.whole {
					t.Errorf("got %q, whole %v; want %d findings, whole %v", describe(got.Findings), got.Whole,
						test.given, test.whole)
				}
			})
		}
	}
}

// A screening gives only the findings its caller keeps, and counts only those toward maxFindings, so findings the
// caller passes over, of a class it doesn't act on or in a field it doesn't read the class in, don't crowd out those it
// acts on; joined, a run's part in a field where it isn't kept isn't given. A nil Keep keeps every finding. A field
// cut at maxLength leaves the screening less than whole, whatever it keeps.
func TestOnlyTheFindingsACallerKeepsAreGivenAndCounted(t *testing.T) {
	const document = `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c"},
  {"id": "w", "type": "words", "class": "l", "lists": ["words"]}], "limits": {"maxLength": 30, "maxFindings": 1},
  "lists": {"words": ["zorb"]}}`
	tests := []struct {
		name   string
		joined bool
		keep   detect.Keep
		fields []detect.Field
		want   []string
		whole  bool
	}{
		{"a class it doesn't keep isn't given", false, only("c"),
			[]detect.Field{{Name: "a", Text: "zorb 11111111"}}, []string{"n/c a@5-13"}, true},
		{"nor counted", false, only("c"),
			[]detect.Field{{Name: "a", Text: "zorb zorb zorb 11111111"}}, []string{"n/c a@15-23"}, true},
		{"a class kept in one field only", false, only("c", "b"),
			[]detect.Field{{Name: "a", Text: "11111111"}, {Name: "b", Text: "22222222"}}, []string{"n/c b@0-8"}, true},
		{"joined, a class it doesn't keep isn't counted", true, only("c"),
			[]detect.Field{{Name: "a", Text: "zorb zorb"}, {Name: "b", Text: "11111111"}}, []string{"n/c b@0-8"}, true},
		{"joined, a run's part where it isn't kept isn't given", true, only("c", "b"),
			[]detect.Field{{Name: "a", Text: "1234"}, {Name: "b", Text: "5678"}}, []string{"n/c b@0-4"}, true},
		{"every finding, kept by nil", false, nil,
			[]detect.Field{{Name: "a", Text: "zorb 11111111"}}, []string{"w/l a@0-4"}, false},
		{"a field cut at maxLength, keeping nothing", false, only("none"),
			[]detect.Field{{Name: "a", Text: strings.Repeat("zorb ", 7)}}, nil, false},
		{"joined, a field cut at maxLength, keeping nothing", true, only("none"),
			[]detect.Field{{Name: "a", Text: strings.Repeat("zorb ", 7)}}, nil, false},
	}
	screen := mustRead(t, document)
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			find := screen.Find
			if test.joined {
				find = screen.FindJoined
			}
			got := find(test.keep, test.fields...)
			if !slices.Equal(describe(got.Findings), test.want) || got.Whole != test.whole {
				t.Errorf("got %q, whole %v; want %q, whole %v", describe(got.Findings), got.Whole, test.want,
					test.whole)
			}
		})
	}
}
