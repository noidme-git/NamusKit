package strict_test

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// target is a type the unit tables read documents into, made afresh, holding values a refused document leaves as
// they are, and how it's read: as a file or a value, with the options given.
type target struct {
	name    string
	make    func() any
	isFile  bool
	options []strict.Option
}

// hiddenText is the caller's rule the fuzz test reads documents with, as TestRefuseText's: text that holds "hush", or
// is 42.
func hiddenText() strict.Option {
	return strict.RefuseText("hidden text", func(text string) bool { return strings.Contains(text, "hush") || text == "42" })
}

// fuzzTargets are the types FuzzDecode reads each document into: every type a unit table gives its documents.
func fuzzTargets() []target {
	return []target{
		{"a profile", func() any { return &profile{Name: "before", Ignored: "kept"} }, true, nil},
		{"halves, with a rule of the caller's", func() any { return &halves{Name: "before"} }, true,
			[]strict.Option{hiddenText()}},
		{"any value", func() any { return new(any) }, false, nil},
		{"a field of any value", func() any { return &anything{} }, false, nil},
		{"a map", func() any { return &map[string]int{"before": 1} }, false, nil},
		{"maps of every kind of key", func() any { return &keyed{} }, false, nil},
		{"fields of any value that hold pointers", func() any {
			return &holder{Extra: &Extra{More: &owner{}}, Any: &owner{Owner: "before"}, List: []any{&rule{}},
				Map: map[string]any{"k": &owner{}}, Point: new(any), Inner: &holder{Any: &owner{}}}
		}, false, nil},
		{"fields a caller holds too", func() any {
			note := "before"
			return &pointed{Note: &note, Sets: map[string]int{"a": 1}, List: []rule{{ID: "before"}},
				Any: &owner{Owner: "before"}}
		}, false, nil},
		{"a value that reads itself strictly", func() any { return &branch{} }, false, nil},
	}
}

// FuzzDecode reads any document into each type the unit tables use and holds strict to what it promises: no panic; a
// refusal within its bounds (testkit.CheckRefusal); a refused document stores nothing, not even through the pointers
// the value held; and a document it takes is one JSON value, nested at most 128 deep, with no key given twice in any
// object, which encoding/json reads as the same value. With the caller's rule, it takes no text the rule refuses, and
// no refusal's path repeats it. Its seeds hold every document a unit table refuses.
func FuzzDecode(f *testing.F) {
	// Beside the unit tables' refusals, documents at strict's edges that it takes: the deepest nesting it reads, each
	// in arrays and in objects; numbers at their fields' bounds; keys spelt with escapes; every kind of map key; any
	// value, null and bytes; space around the value; and text the caller's rule just misses.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"v":1,"name":"base","owner":"ops","rules":[{"id":"kind","kind":1,"limit":3,"share":0.5,"on":true,`+
			`"tags":[["k","1"]],"step":2,"pair":[1,2]}],"sets":{"a":["x"]},"extra":{"any":[1,{"b":null}]},`+
			`"note":null,"seed":"AQI="}`),
		[]byte(deep(128, "1", true)),
		[]byte(strings.Repeat(`{"a":`, 128)+"1"+strings.Repeat("}", 128)),
		[]byte(`{"v":1,"rules":[{"kind":-9223372036854775808,"limit":255,"share":1.7976931348623157e308}]}`),
		[]byte(`{"v":1,"rules":[{"kind":9223372036854775807,"limit":0,"share":-0.0}]}`),
		[]byte(`{"v":1,"n\u0061me":"\u00e9\ud83d\ude00","r\u0075les":[]}`),
		[]byte(`{"ints":{"-9":"a","+1":"b"},"small":{"-128":"c","127":"d"},"unsigned":{"65535":"e"},`+
			`"days":{"mon":"f"},"names":{"1.5":"g"}}`),
		[]byte(`{"v":1,"extra":null,"note":"","seed":"","sets":{},"rules":[]}`),
		[]byte(" \t\r\n{\"v\" : 1 } \n"),
		[]byte(`{"v":1,"name":"hus","words":{"hus h":"41"},"extra":[41,43,420,4.2e1]}`),
		[]byte(`{"any":{"owner":"x"},"list":[{"id":"a"}],"map":{"k":{"owner":"y"}},"point":{"OWNER":"z"},`+
			`"inner":{"any":{"owner":"w"}},"more":{"owner":"v"}}`),
		[]byte(`{"next":{"next":{"leaf":{"a":{"b":{}}}}}}`),
	)
	f.Fuzz(func(t *testing.T, doc []byte) {
		read := readJSON(doc)
		for _, each := range fuzzTargets() {
			got := each.make()
			var err error
			if each.isFile {
				err = strict.DecodeFile(doc, got, each.options...)
			} else {
				err = strict.Decode(doc, got, each.options...)
			}
			testkit.CheckRefusal(t, err)
			if err != nil {
				if want := each.make(); !reflect.DeepEqual(got, want) {
					t.Errorf("%s: a refused document stored %+v", each.name, got)
				}
				if refusals, isRefusals := errors.AsType[strict.Errors](err); isRefusals && each.options != nil {
					for _, refusal := range refusals {
						if strings.Contains(refusal.Path, "hush") {
							t.Errorf("%s: a refusal's path repeats text the rule refused: %q", each.name, refusal.Path)
						}
					}
				}
				continue
			}
			if !read.isOneValue || read.hasDuplicateKey || read.depth > 128 {
				t.Errorf("%s: took a document that isn't one JSON value nested at most 128 deep with no key "+
					"given twice: %+v", each.name, read)
			}
			viaJSON := each.make()
			if jsonErr := json.Unmarshal(doc, viaJSON); jsonErr != nil || !reflect.DeepEqual(got, viaJSON) {
				t.Errorf("%s: read %+v; encoding/json reads %+v (%v)", each.name, got, viaJSON, jsonErr)
			}
			if each.options != nil {
				for _, text := range read.texts {
					if strings.Contains(text, "hush") || text == "42" {
						t.Errorf("%s: took text the rule refuses", each.name)
					}
				}
			}
		}
	})
}

// jsonRead is what encoding/json's tokens show of a document, read with nothing of strict's: whether it's one JSON
// value with nothing after it, whether an object anywhere gives one key twice, how deep its arrays and objects nest,
// and every key, string and number it holds, as text.
type jsonRead struct {
	isOneValue      bool
	hasDuplicateKey bool
	depth           int
	texts           []string
}

// readJSON reads doc's tokens as jsonRead says.
func readJSON(doc []byte) jsonRead {
	decoder := json.NewDecoder(bytes.NewReader(doc))
	decoder.UseNumber()
	var read jsonRead
	if !read.value(decoder, 1) {
		return read
	}
	_, err := decoder.Token()
	read.isOneValue = err == io.EOF
	return read
}

// value reads one value of the document at depth, the depth an array or object it starts would have, and reports
// whether it is one.
func (r *jsonRead) value(decoder *json.Decoder, depth int) bool {
	token, err := decoder.Token()
	if err != nil {
		return false
	}
	switch token := token.(type) {
	case json.Delim:
		r.depth = max(r.depth, depth)
		keys := map[string]bool{}
		for decoder.More() {
			if token == '{' {
				key, err := decoder.Token()
				if err != nil {
					return false
				}
				text, _ := key.(string)
				r.hasDuplicateKey = r.hasDuplicateKey || keys[text]
				keys[text] = true
				r.texts = append(r.texts, text)
			}
			if !r.value(decoder, depth+1) {
				return false
			}
		}
		_, err := decoder.Token()
		return err == nil
	case string:
		r.texts = append(r.texts, token)
	case json.Number:
		r.texts = append(r.texts, string(token))
	}
	return true
}
