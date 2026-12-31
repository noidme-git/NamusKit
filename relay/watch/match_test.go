package watch_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// seller is the public key the listings below are by.
var seller = strings.Repeat("5", 64)

// listing is a listing of kind 30402 with tags after its d, as nip99 reads it from its event. It fails the test when
// nip99 finds a field malformed, unless the test expects a malformed one.
func listing(t *testing.T, tags ...[]string) nip99.Listing {
	t.Helper()
	return listingOf(t, 30402, tags...)
}

// listingOf is listing of another kind.
func listingOf(t *testing.T, kind nostr.Kind, tags ...[]string) nip99.Listing {
	t.Helper()
	event := nostr.Event{PubKey: seller, Kind: kind, Tags: append([][]string{{"d", "lamp-1"}}, tags...)}
	testkit.CheckSeeds(t, "FuzzMatch", nostrtest.JSON(event))
	read, _ := nip99.Read(event)
	return read
}

// chain is the g tags of a listing's cell at every length from 3 to its own, coarsest first.
func chain(cell string) [][]string {
	var tags [][]string
	for length := 3; length <= len(cell); length++ {
		tags = append(tags, []string{"g", cell[:length]})
	}
	return tags
}

// tagged is tags after more.
func tagged(tags [][]string, more ...[]string) [][]string {
	return append(append([][]string(nil), tags...), more...)
}

// sampleWatch is a watch of two cells, two topics and two labels in a catalogue's namespace, for listings of kind
// 30402.
func sampleWatch() watch.Watch {
	return watch.Watch{
		Cells:          []string{"tdr1v", "u4pru"},
		Topics:         []string{"bikes", "books"},
		LabelNamespace: "org.example.catalogue",
		Labels:         []string{"free", "boxed"},
		Kinds:          []nostr.Kind{30402},
	}
}

func TestMatch(t *testing.T) {
	topicAndLabel := [][]string{{"t", "bikes"}, {"l", "free", "org.example.catalogue"}}
	tests := []struct {
		name    string
		listing nip99.Listing
		edit    func(*watch.Watch)
		want    bool
	}{
		{"in a watched cell, with a watched topic and label", listing(t, tagged(chain("tdr1vx"), topicAndLabel...)...),
			nil, true},
		{"in the other watched cell", listing(t, tagged(chain("u4prux"), topicAndLabel...)...), nil, true},
		{"filed at the watched cell's own length", listing(t, tagged(chain("tdr1v"), topicAndLabel...)...), nil, true},
		{"its chain in any order", listing(t, tagged([][]string{{"g", "tdr1vx"}, {"g", "tdr"}, {"g", "tdr1v"},
			{"g", "tdr1"}}, topicAndLabel...)...), nil, true},
		{"filed only coarser than the watched cell, so perhaps outside it",
			listing(t, tagged(chain("tdr1"), topicAndLabel...)...), nil, false},
		{"in a cell beside the watched one", listing(t, tagged(chain("tdr1yx"), topicAndLabel...)...), nil, false},
		{"cells of two places, each in a watched cell",
			listing(t, tagged([][]string{{"g", "tdr1vx"}, {"g", "u4prux"}}, topicAndLabel...)...), nil, false},
		{"a cell that isn't a prefix of the finest",
			listing(t, tagged([][]string{{"g", "u4pr"}, {"g", "tdr1vx"}}, topicAndLabel...)...), nil, false},
		{"no cell", listing(t, topicAndLabel...), nil, false},
		{"one cell given twice", listing(t, tagged([][]string{{"g", "tdr1vx"}, {"g", "tdr1vx"}}, topicAndLabel...)...),
			nil, false},
		{"a malformed cell, which nip99 leaves out with the rest",
			listing(t, tagged(tagged(chain("tdr1vx"), []string{"g", "TDR"}), topicAndLabel...)...), nil, false},
		{"one of its topics watched", listing(t, tagged(chain("tdr1vx"), []string{"t", "cars"}, []string{"t", "books"},
			[]string{"l", "free", "org.example.catalogue"})...), nil, true},
		{"no topic watched", listing(t, tagged(chain("tdr1vx"), []string{"t", "cars"},
			[]string{"l", "free", "org.example.catalogue"})...), nil, false},
		{"no topic, by a watch of any", listing(t, tagged(chain("tdr1vx"),
			[]string{"l", "free", "org.example.catalogue"})...), func(w *watch.Watch) { w.Topics = nil }, true},
		{"one of its labels watched", listing(t, tagged(chain("tdr1vx"), []string{"t", "bikes"},
			[]string{"l", "worn", "org.example.catalogue"}, []string{"l", "boxed", "org.example.catalogue"})...), nil,
			true},
		{"a watched label in another namespace", listing(t, tagged(chain("tdr1vx"), []string{"t", "bikes"},
			[]string{"l", "free", "org.example.other"})...), nil, false},
		{"a watched label with no mark, which NIP-32 puts in ugc", listing(t, tagged(chain("tdr1vx"),
			[]string{"t", "bikes"}, []string{"l", "free"})...), func(w *watch.Watch) { w.LabelNamespace = "ugc" }, true},
		{"no label, by a watch of any", listing(t, tagged(chain("tdr1vx"), []string{"t", "bikes"})...),
			func(w *watch.Watch) { w.Labels = nil }, true},
		{"no label, by a watch of some", listing(t, tagged(chain("tdr1vx"), []string{"t", "bikes"})...), nil, false},
		{"a kind the watch doesn't list", listingOf(t, 30403, tagged(chain("tdr1vx"), topicAndLabel...)...), nil, false},
		{"one of the kinds the watch lists", listingOf(t, 30403, tagged(chain("tdr1vx"), topicAndLabel...)...),
			func(w *watch.Watch) { w.Kinds = []nostr.Kind{30402, 30403} }, true},
		{"an event of a kind that isn't addressable, so no listing's address",
			listingOf(t, 1, tagged(chain("tdr1vx"), topicAndLabel...)...),
			func(w *watch.Watch) { w.Kinds = []nostr.Kind{1} }, false},
		{"a d given twice, so no address", listing(t, tagged(tagged(chain("tdr1vx"), []string{"d", "lamp-2"}),
			topicAndLabel...)...), func(w *watch.Watch) { w.Kinds = []nostr.Kind{0, 30402} }, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := sampleWatch()
			if test.edit != nil {
				test.edit(&w)
			}
			if got := watch.Match(test.listing, w); got != test.want {
				t.Errorf("Match = %v, want %v", got, test.want)
			}
		})
	}
}

func TestPlace(t *testing.T) {
	tests := []struct {
		name      string
		cells     []string
		want      string
		wantFound bool
	}{
		{"a chain, coarsest first", []string{"tdr", "tdr1", "tdr1v", "tdr1vx"}, "tdr1vx", true},
		{"a chain in any order", []string{"tdr1v", "tdr1vx", "tdr", "tdr1"}, "tdr1vx", true},
		{"one cell", []string{"u4pru"}, "u4pru", true},
		{"a chain with lengths left out", []string{"tdr", "tdr1vx"}, "tdr1vx", true},
		{"no cell", nil, "", false},
		{"two cells of one length", []string{"tdr1vx", "tdr1vy"}, "", false},
		{"one cell given twice", []string{"tdr1", "tdr1"}, "", false},
		{"a cell that isn't a prefix of the finest", []string{"u4pr", "tdr1vx"}, "", false},
		{"text that isn't a cell", []string{"TDR1V"}, "", false},
		{"text longer than a cell", []string{"tdr1vxyzbcdef"}, "", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var tags [][]string
			for _, cell := range test.cells {
				tags = append(tags, []string{"g", cell})
			}
			listing(t, tags...) // the seeds of FuzzMatch hold the listing that gives the cells
			got, found := watch.Place(nip99.Listing{Cells: test.cells})
			if got != test.want || found != test.wantFound {
				t.Errorf("Place = %q, %v; want %q, %v", got, found, test.want, test.wantFound)
			}
		})
	}
}
