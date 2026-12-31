package index_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestWordsAndPhrasesAreFound(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "Two batteries and a charger.", []string{"title", "Cordless drill"},
		[]string{"summary", "Barely used"}))
	w.put(listing(2, "A drill press, bench mounted.", []string{"title", "Bench press"},
		[]string{"location", "Old town"}))
	w.put(listing(3, "Mounted on a bench, never used.", []string{"title", "Vice"},
		[]string{"summary", "Heavy cast iron"}, []string{"l", "boxed", namespace}))
	tests := []struct {
		name   string
		search string
		want   []int
	}{
		{"a word in a title", "cordless", []int{1}},
		{"a word in the content", "charger", []int{1}},
		{"a word in the location", "town", []int{2}},
		{"a word in the attributes", "boxed", []int{3}},
		{"a word several hold, the title's match first", "drill", []int{1, 2}},
		{"every word found, in any field", "drill bench", []int{2}},
		{"a word no document holds finds nothing", "hammer", nil},
		{"one missing word finds nothing", "drill hammer", nil},
		{"words keyed as the documents' are", "DRILL Bench", []int{2}},
		{"a phrase, its words in a row", `"bench press"`, []int{2}},
		{"a phrase across a comma", `"press bench"`, []int{2}},
		{"a phrase's words apart, or out of order", `"mounted bench"`, nil},
		{"a phrase stays in one field", `"drill barely"`, nil},
		{"a phrase and a word", `"cast iron" bench`, []int{3}},
		{"a phrase of one word is a word", `"vice"`, []int{3}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := w.search(text(test.search)); !slices.Equal(got, test.want) {
				t.Errorf("Search(%q) = %v, want %v", test.search, got, test.want)
			}
		})
	}
}

// A price's band label finds its listing by the whole label (#l), as a relay matches one, never as a word: a search for
// 100 finds what says 100, not every listing priced in the band from 100.
func TestAPricesBandLabelIsFoundExactlyAndNotAsAWord(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "A drill.", []string{"price", "150", "XYZ"}, []string{"L", namespace},
		[]string{"l", "price:XYZ:100", namespace}))
	w.put(listing(2, "A box of 100 screws.", []string{"price", "5", "XYZ"}))
	if got := w.search(text("100")); !slices.Equal(got, []int{2}) {
		t.Errorf("a search for 100 found %v, want 2 alone: 1 is in the band from 100, and says 100 nowhere", got)
	}
	banded := nostr.Filter{Tags: map[string][]string{"l": {"price:XYZ:100"}}}
	if got := w.search(with(banded, "drill")); !slices.Equal(got, []int{1}) {
		t.Errorf("the band's label found %v, want 1", got)
	}
}
