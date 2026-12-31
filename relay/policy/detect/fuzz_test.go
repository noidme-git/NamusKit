package detect_test

import (
	"bytes"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// problems are the problems the package names, one of which every refusal gives.
func problems() []detect.Problem {
	return []detect.Problem{detect.Malformed, detect.NewerVersion, detect.MissingKey, detect.UnexpectedKey,
		detect.WrongType, detect.OutOfRange, detect.InvalidName, detect.InvalidValue, detect.UnknownDetectorType,
		detect.RepeatedID, detect.UnknownList}
}

// FuzzRead reads any bytes as a text screen's document, twice, and holds Read to its doc and DocumentError's, apart
// from the code: it gives a screen or a refusal, never both; a refusal is a *DocumentError of a problem the package
// names, at a JSON Pointer (RFC 6901); bytes that aren't UTF-8, or that encoding/json doesn't read as one JSON value
// with no key given twice, nested at most 128 deep (testkit.ReadJSON), are Malformed, at the whole document, as is
// any other Malformed document; any other refusal is at a value the document holds, or, for a missing key, where the
// key would be: in a value the document holds, which has no such key; and the second reading gives what the first
// did, the same refusal or a screen that finds what the first finds in the document's own texts, each text a field,
// field by field and joined, each finding in a field it was given and on whole characters of its text. Its seeds hold
// every document TestReadLoadsTheFormat and TestReadRefusesWithThePath read.
func FuzzRead(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, document []byte) {
		screen, err := detect.Read(document)
		again, errAgain := detect.Read(document)
		if !reflect.DeepEqual(err, errAgain) {
			t.Errorf("a document read twice was refused with %v, then with %v", err, errAgain)
		}
		read := testkit.ReadJSON(document)
		if err != nil {
			checkRefusal(t, document, read, screen, err)
			return
		}
		if screen == nil || again == nil {
			t.Fatalf("Read gave no screen and no refusal")
		}
		if !isStrictJSON(document, read) {
			t.Errorf("took a document that isn't UTF-8, or isn't one JSON value nested at most 128 deep with no key "+
				"given twice: %+v", read)
		}
		checkSameScreens(t, screen, again, read.Texts)
	})
}

// isStrictJSON reports whether document is UTF-8, and one JSON value with no key given twice, nested at most 128
// deep, as read shows it.
func isStrictJSON(document []byte, read testkit.JSONRead) bool {
	return utf8.Valid(document) && read.IsOneValue && !read.HasDuplicateKey && read.Depth <= 128
}

// checkRefusal holds a refusal of document to DocumentError's doc: it comes with no screen; it's a *DocumentError of a
// problem the package names, at a JSON Pointer; it's Malformed, at the whole document, when the document isn't strict
// JSON, and at the whole document whenever it's Malformed; and otherwise it's at a value the document holds, or, for
// a missing key, where the key would be, in a value the document holds that has no such key.
func checkRefusal(t *testing.T, document []byte, read testkit.JSONRead, screen *detect.Screen, err error) {
	t.Helper()
	refusal, isRefusal := errors.AsType[*detect.DocumentError](err)
	if !isRefusal || !slices.Contains(problems(), refusal.Problem) || !isPointer(refusal.Path) {
		t.Fatalf("a refusal that isn't a DocumentError of a problem the package names at a JSON Pointer: %.200v", err)
	}
	if screen != nil {
		t.Errorf("refused with %v, giving a screen", refusal)
	}
	if !isStrictJSON(document, read) || refusal.Problem == detect.Malformed {
		if refusal.Problem != detect.Malformed || refusal.Path != "" {
			t.Errorf("refused with %.200v; a document that isn't strict JSON is %s, and a %s one is refused at "+
				"the whole document", refusal, detect.Malformed, detect.Malformed)
		}
		return
	}
	var root any
	decoder := json.NewDecoder(bytes.NewReader(document))
	decoder.UseNumber()
	if err := decoder.Decode(&root); err != nil {
		t.Fatalf("encoding/json reads the document as one JSON value, yet can't decode it: %v", err)
	}
	_, found := resolve(root, refusal.Path)
	if refusal.Problem != detect.MissingKey {
		if !found {
			t.Errorf("refused with %.200v, at a place that holds no value of the document", refusal)
		}
		return
	}
	cut := strings.LastIndexByte(refusal.Path, '/')
	if cut < 0 || found {
		t.Errorf("refused with %.200v, at a key the document holds or at no key", refusal)
		return
	}
	if _, parentFound := resolve(root, refusal.Path[:cut]); !parentFound {
		t.Errorf("refused with %.200v, in a value the document doesn't hold", refusal)
	}
}

// isPointer reports whether path is a JSON Pointer as RFC 6901 writes one: empty, or reference tokens each after a
// "/", in which a "~" is always the start of "~0" or "~1".
func isPointer(path string) bool {
	if path != "" && path[0] != '/' {
		return false
	}
	for index := 0; index < len(path); index++ {
		if path[index] == '~' && (index+1 == len(path) || path[index+1] != '0' && path[index+1] != '1') {
			return false
		}
	}
	return true
}

// resolve gives the value the JSON Pointer path names in doc, as encoding/json decodes a document, and whether there
// is one, as RFC 6901 reads a pointer: each reference token, with "~1" read as "/" and then "~0" as "~", is a key of
// an object or the index of an element of an array, in decimal digits with no leading zero.
func resolve(doc any, path string) (any, bool) {
	if path == "" {
		return doc, true
	}
	for _, token := range strings.Split(path[1:], "/") {
		token = strings.ReplaceAll(strings.ReplaceAll(token, "~1", "/"), "~0", "~")
		switch value := doc.(type) {
		case map[string]any:
			next, found := value[token]
			if !found {
				return nil, false
			}
			doc = next
		case []any:
			index, err := strconv.Atoi(token)
			if err != nil || index < 0 || index >= len(value) || strconv.Itoa(index) != token {
				return nil, false
			}
			doc = value[index]
		default:
			return nil, false
		}
	}
	return doc, true
}

// checkSameScreens holds two screens read from one document to finding the same in its texts, each text a field named
// by its index, field by field and joined; and each finding to Find's doc: in a field it was given, from the start of
// a character of its text to the end of one.
func checkSameScreens(t *testing.T, first, second *detect.Screen, texts []string) {
	t.Helper()
	fields := make([]detect.Field, len(texts))
	for index, text := range texts {
		fields[index] = detect.Field{Name: strconv.Itoa(index), Text: text}
	}
	for _, find := range []func(*detect.Screen, detect.Keep, ...detect.Field) detect.Screening{
		(*detect.Screen).Find, (*detect.Screen).FindJoined,
	} {
		// A nil Keep keeps every finding, so the screens are held to all they find.
		screened := find(first, nil, fields...)
		if again := find(second, nil, fields...); !reflect.DeepEqual(screened, again) {
			t.Errorf("two screens read from one document found %v (whole %t), then %v (whole %t)",
				describe(screened.Findings), screened.Whole, describe(again.Findings), again.Whole)
		}
		for _, finding := range screened.Findings {
			index, err := strconv.Atoi(finding.Field)
			if err != nil || index < 0 || index >= len(fields) {
				t.Errorf("a finding in the field %q, which wasn't given", finding.Field)
				continue
			}
			text, span := fields[index].Text, finding.Span
			if span.Start < 0 || span.Start >= span.End || span.End > len(text) || !utf8.RuneStart(text[span.Start]) ||
				span.End < len(text) && !utf8.RuneStart(text[span.End]) {
				t.Errorf("a finding of %s at %d-%d in a field of %d bytes, not on whole characters", finding.Detector,
					span.Start, span.End, len(text))
			}
		}
	}
}
