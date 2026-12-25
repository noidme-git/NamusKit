package detect_test

import (
	"slices"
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
			if got := describe(find(test.fields...)); !slices.Equal(got, test.want) {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}
