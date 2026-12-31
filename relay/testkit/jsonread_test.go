package testkit_test

import (
	"reflect"
	"strings"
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

func TestHoldsKeyFindsEveryPlantedKeyWhereverItStands(t *testing.T) {
	const hex = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcde"
	tests := []struct {
		name string
		doc  string
		want bool
	}{
		{"a raw key", `{"a":["$KEY"]}`, true},
		{"a raw key in capitals", `["` + strings.ToUpper(hex) + `F"]`, true},
		{"a raw key as a number", `[` + strings.Repeat("9", 64) + `]`, true},
		{"a raw key as an object's key, inside other text", `{"x$KEY.":0}`, true},
		{"a raw key a digit short", `["` + hex + `"]`, false},
		{"a Nostr secret key", `"$NSEC"`, true},
		{"a PEM block", `{"a":{"b":"$PEM"}}`, true},
		{"a credential", `["$BEARER"]`, true},
		{"a credential in JSON's escapes", `["\u0062earer\t0123456789abcdefghij"]`, true},
		{"the word in another word", `["forbearer 0123456789abcdefghij"]`, false},
		{"no key", `{"key":"member.key","ssh":["/usr/bin/ssh"]}`, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := testkit.ReadJSON(testkit.PlantKeys([]byte(test.doc))).HoldsKey(); got != test.want {
				t.Errorf("HoldsKey of %s = %v, want %v", test.doc, got, test.want)
			}
		})
	}
}
