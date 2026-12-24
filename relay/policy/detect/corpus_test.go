package detect_test

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// The corpora are in testdata/corpus/<language>/<type>.json: one for each detector type in each language, English,
// Hindi, and Hindi written in Latin letters. They hold made-up words, names and numbers, never a real person, place
// or app, and every host in them is one kept for examples (RFC 2606 and RFC 6761), so the names test passes over them.
var (
	corpusLanguages = []string{"en", "hi", "hinglish"}
	detectorTypes   = []string{"digits", "checkedNumber", "links", "email", "words", "reservedNames"}
)

// corpus is one corpus file: a screen's document whose detectors are all of the file's type, and texts in the file's
// language, each with what the screen finds in it, written "id/class: the text found".
type corpus struct {
	Document json.RawMessage `json:"document"`
	Texts    []struct {
		Text  string   `json:"text"`
		Found []string `json:"found"`
	} `json:"texts"`
}

// readCorpus reads a corpus file strictly: a key the corpus doesn't have is an error.
func readCorpus(t *testing.T, file string) corpus {
	t.Helper()
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatalf("no corpus: %v", err)
	}
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	var c corpus
	if err := decoder.Decode(&c); err != nil {
		t.Fatalf("%s: %v", file, err)
	}
	if len(c.Texts) == 0 {
		t.Fatalf("%s has no texts", file)
	}
	return c
}

// typesOf gives the types of a document's detectors.
func typesOf(t *testing.T, document json.RawMessage) []string {
	t.Helper()
	var d struct {
		Detectors []struct {
			Type string `json:"type"`
		} `json:"detectors"`
	}
	if err := json.Unmarshal(document, &d); err != nil {
		t.Fatal(err)
	}
	var types []string
	for _, detector := range d.Detectors {
		types = append(types, detector.Type)
	}
	return types
}

// foundIn writes each finding as "id/class: the text found".
func foundIn(text string, findings []detect.Finding) []string {
	found := []string{}
	for _, f := range findings {
		found = append(found, f.Detector+"/"+f.Class+": "+text[f.Span.Start:f.Span.End])
	}
	return found
}

// isExampleHost reports whether a link or an address found is under a host kept for examples, or is spelled out with
// no dot: example.com, example.net and example.org, and the endings example, test and invalid.
func isExampleHost(found string) bool {
	host := strings.ToLower(found)
	if !strings.Contains(host, ".") {
		return true
	}
	for _, kept := range []string{"example.com", "example.net", "example.org", ".example", ".test", ".invalid"} {
		if strings.HasSuffix(host, kept) {
			return true
		}
	}
	return false
}

// Each detector type has a corpus in each language, and the screen finds in each text what its corpus says, every
// link and address under a host kept for examples.
func TestCorpora(t *testing.T) {
	for _, language := range corpusLanguages {
		for _, detectorType := range detectorTypes {
			t.Run(language+"/"+detectorType, func(t *testing.T) {
				c := readCorpus(t, filepath.Join("testdata", "corpus", language, detectorType+".json"))
				for _, other := range typesOf(t, c.Document) {
					if other != detectorType {
						t.Fatalf("a %s corpus has a %s detector", detectorType, other)
					}
				}
				screen := mustRead(t, string(c.Document))
				for _, text := range c.Texts {
					found := foundIn(text.Text, screen.Find(detect.Field{Text: text.Text}))
					want := text.Found
					if want == nil {
						want = []string{}
					}
					if !slices.Equal(found, want) {
						t.Errorf("Find(%+q) = %q, want %q", text.Text, found, want)
					}
					if detectorType != "links" && detectorType != "email" {
						continue
					}
					for _, f := range found {
						if _, host, _ := strings.Cut(f, ": "); !isExampleHost(host) {
							t.Errorf("%+q is found under a host not kept for examples", f)
						}
					}
				}
			})
		}
	}
}

// The corpus folder holds only the corpora TestCorpora reads, so none sits there unread.
func TestCorpusFolderHoldsOnlyTheCorpora(t *testing.T) {
	var want, got []string
	for _, language := range corpusLanguages {
		for _, detectorType := range detectorTypes {
			want = append(want, filepath.Join(language, detectorType+".json"))
		}
	}
	root := filepath.Join("testdata", "corpus")
	err := filepath.WalkDir(root, func(file string, entry os.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		relative, err := filepath.Rel(root, file)
		got = append(got, relative)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	slices.Sort(want)
	slices.Sort(got)
	if !slices.Equal(got, want) {
		t.Errorf("the corpus folder holds %q, want %q", got, want)
	}
}
