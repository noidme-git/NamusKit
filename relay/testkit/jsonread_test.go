package testkit_test

import (
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestReadJSONShowsWhatEncodingJSONsTokensShow(t *testing.T) {
	tests := []struct {
		name string
		doc  string
		want testkit.JSONRead
	}{
		{"an object", `{"a":1,"b":"c"}`, testkit.JSONRead{IsOneValue: true, Depth: 1, Texts: []string{"a", "1", "b", "c"}}},
		{"a string alone", ` "x" `, testkit.JSONRead{IsOneValue: true, Texts: []string{"x"}}},
		{"no text", `[true,null,{}]`, testkit.JSONRead{IsOneValue: true, Depth: 2}},
		{"nesting", `[[{"k":[2.5e1]}]]`, testkit.JSONRead{IsOneValue: true, Depth: 4, Texts: []string{"k", "2.5e1"}}},
		{"escapes, read as the document means them", `{"\u0061":"\ud83d\ude00\n"}`,
			testkit.JSONRead{IsOneValue: true, Depth: 1, Texts: []string{"a", "\U0001F600\n"}}},
		{"a key given twice", `{"a":1,"a":2}`,
			testkit.JSONRead{IsOneValue: true, HasDuplicateKey: true, Depth: 1, Texts: []string{"a", "1", "a", "2"}}},
		{"a key given twice deeper", `[{"a":{"b":1,"b":1}},{"b":0}]`,
			testkit.JSONRead{IsOneValue: true, HasDuplicateKey: true, Depth: 3, Texts: []string{"a", "b", "1", "b", "1", "b", "0"}}},
		{"one key in two objects", `[{"a":1},{"a":2}]`,
			testkit.JSONRead{IsOneValue: true, Depth: 2, Texts: []string{"a", "1", "a", "2"}}},
		{"two values", `1 2`, testkit.JSONRead{Texts: []string{"1"}}},
		{"a value cut short", `{"a":[1`, testkit.JSONRead{Depth: 2, Texts: []string{"a", "1"}}},
		{"not JSON", `{a:1}`, testkit.JSONRead{Depth: 1}},
		{"nothing", ``, testkit.JSONRead{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := testkit.ReadJSON([]byte(test.doc)); !reflect.DeepEqual(got, test.want) {
				t.Errorf("got %+v, want %+v", got, test.want)
			}
		})
	}
}
