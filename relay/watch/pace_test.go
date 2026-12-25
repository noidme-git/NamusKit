package watch_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// A watch's Search is what it finds and how often it alerts: its cells, topics, label namespace, labels and kinds,
// each list as a set, and its quiet period. A watch put again with another pass or end, as its device renews it, or
// with its lists in another order, has the same Search; one with any of the rest changed has another.
func TestASearchIsWhatAWatchFindsAndHowOften(t *testing.T) {
	base := func() watch.Watch {
		return watch.Watch{Cells: []string{"tdr1v", "tdr1y"}, Topics: []string{"bikes", "books"},
			LabelNamespace: "ugc", Labels: []string{"free", "swap"}, Kinds: []nostr.Kind{1, 30402},
			QuietPeriod: 15 * time.Minute, Pass: []byte{1}, Expires: now.Add(day)}
	}
	tests := []struct {
		name string
		edit func(w *watch.Watch)
		same bool
	}{
		{"another pass", func(w *watch.Watch) { w.Pass = []byte{2} }, true},
		{"another end", func(w *watch.Watch) { w.Expires = w.Expires.Add(day) }, true},
		{"its lists in another order", func(w *watch.Watch) {
			w.Cells = []string{"tdr1y", "tdr1v"}
			w.Topics = []string{"books", "bikes"}
			w.Labels = []string{"swap", "free"}
			w.Kinds = []nostr.Kind{30402, 1}
		}, true},
		{"another cell", func(w *watch.Watch) { w.Cells = []string{"tdr1v", "tdr1z"} }, false},
		{"one cell fewer", func(w *watch.Watch) { w.Cells = []string{"tdr1v"} }, false},
		{"another topic", func(w *watch.Watch) { w.Topics = []string{"bikes", "beds"} }, false},
		{"no topics, for any", func(w *watch.Watch) { w.Topics = nil }, false},
		{"another label namespace", func(w *watch.Watch) { w.LabelNamespace = "org.example" }, false},
		{"another label", func(w *watch.Watch) { w.Labels = []string{"free", "sold"} }, false},
		{"another kind", func(w *watch.Watch) { w.Kinds = []nostr.Kind{30402} }, false},
		{"another quiet period", func(w *watch.Watch) { w.QuietPeriod = time.Hour }, false},
		{"a topic given as a label", func(w *watch.Watch) {
			w.Topics, w.Labels = []string{"bikes", "books", "free"}, []string{"swap"}
		}, false},
		{"a word split across two", func(w *watch.Watch) { w.Topics = []string{"bik", "esbooks"} }, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := base()
			test.edit(&w)
			if got := w.Search() == base().Search(); got != test.same {
				t.Errorf("the same Search: got %t, want %t", got, test.same)
			}
		})
	}
}
