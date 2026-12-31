package detect_test

import (
	"errors"
	"slices"
	"testing"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// textScreenInput is a text screen's document, as its bytes, and the text it screens, when it screens one.
type textScreenInput struct {
	Document string  `json:"document"`
	Text     *string `json:"text"`
}

// textScreenExpect is what the kit's text screen makes of a case: what it finds in the text, or why it refuses the
// document.
type textScreenExpect struct {
	Findings *[]kitFinding    `json:"findings"`
	Error    *kitRefusedError `json:"error"`
}

// kitFinding is what the kit's screen finds: which detector, its class, and where, as Unicode-scalar offsets into the
// text, the end excluded.
type kitFinding struct {
	Class    string `json:"class"`
	Detector string `json:"detector"`
	Span     [2]int `json:"span"`
}

// kitRefusedError is why the kit refuses a document: the problem, at its JSON Pointer.
type kitRefusedError struct {
	Path    string `json:"path"`
	Problem string `json:"problem"`
}

// The relay's screen reads the kit's text screen format as the kit does: every document the kit takes it takes, and
// finds in each text what the kit finds, by the same detectors, with the same classes, at the same places, in the same
// order; and it refuses each document the kit refuses, with the kit's problem at the kit's JSON Pointer. A finding's
// place is in UTF-8 bytes here and in Unicode scalars in the kit's, so the test counts the scalars before each end.
// The kit has written the area, so a run without it fails.
func TestTextScreenVectors(t *testing.T) {
	vectors.Require(t, "text-screen").Run(t, func(t *testing.T, c vectors.Case) {
		var input textScreenInput
		var expect textScreenExpect
		c.Decode(t, &input, &expect)
		screen, err := detect.Read([]byte(input.Document))
		switch {
		case expect.Findings != nil && expect.Error == nil && input.Text != nil:
			if err != nil {
				t.Fatalf("Read refused the document: %v", err)
			}
			text := *input.Text
			var got []kitFinding
			for _, f := range screen.Find(nil, detect.Field{Name: "text", Text: text}).Findings {
				got = append(got, kitFinding{Class: f.Class, Detector: f.Detector, Span: [2]int{
					utf8.RuneCountInString(text[:f.Span.Start]), utf8.RuneCountInString(text[:f.Span.End]),
				}})
			}
			if !slices.Equal(got, *expect.Findings) {
				t.Fatalf("Find(%+q) = %+v; want %+v", text, got, *expect.Findings)
			}
		case expect.Findings == nil && expect.Error != nil && input.Text == nil:
			refusal, isRefusal := errors.AsType[*detect.DocumentError](err)
			if !isRefusal || refusal.Path != expect.Error.Path || string(refusal.Problem) != expect.Error.Problem {
				t.Fatalf("Read = %v; want %s at %q", err, expect.Error.Problem, expect.Error.Path)
			}
		default:
			t.Fatal("the case gives neither a text and its findings nor a refused document alone")
		}
	})
}
