package watch

import (
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Match reports whether listing l is one w asks for:
//
//   - l is in one of w's cells: its Place starts with the cell, so it's filed at the cell's length or finer;
//   - it has one of w's topics, unless w has none;
//   - it has one of w's labels in w's label namespace, unless w has none;
//   - its event is one of w's kinds.
//
// A listing with no address, whose event isn't addressable or gives its d more than once, matches nothing, nor does
// one whose cells name no place: a listing filed in fifty places alerts in none of them.
//
// A watch's values are alternatives, and every one of its fields must match: a device that narrows a search by
// labels, such as the bands a price range reaches, sends each band a listing may carry. So a match is a listing the
// device's own search may want, and the device checks it against the whole search.
func Match(l nip99.Listing, w Watch) bool {
	if l.Address == (nostr.Address{}) || !slices.Contains(w.Kinds, l.Address.Kind) {
		return false
	}
	place, found := Place(l)
	if !found || !slices.ContainsFunc(w.Cells, func(cell string) bool { return strings.HasPrefix(place, cell) }) {
		return false
	}
	if len(w.Topics) > 0 && !slices.ContainsFunc(l.Topics, func(topic string) bool {
		return slices.Contains(w.Topics, topic)
	}) {
		return false
	}
	return len(w.Labels) == 0 || slices.ContainsFunc(l.Labels, func(label nip99.Label) bool {
		return label.Namespace == w.LabelNamespace && slices.Contains(w.Labels, label.Value)
	})
}

// Place is the one place listing l's cells name: its finest cell, when every other is a prefix of it and no two are
// of one length, as a listing's g tags give its cell at each length it's filed at. It's false when they name no
// place: no cell, two of one length, one that isn't a prefix of the finest, or text that isn't a cell.
//
// A listing in Place's cell is in each of the cell's prefixes, so a matcher finds the watches of its cells by them.
func Place(l nip99.Listing) (string, bool) {
	var lengths [geohash.MaxLength + 1]bool
	finest := ""
	for _, cell := range l.Cells {
		if !geohash.Valid(cell) || lengths[len(cell)] {
			return "", false
		}
		lengths[len(cell)] = true
		if len(cell) > len(finest) {
			finest = cell
		}
	}
	for _, cell := range l.Cells {
		if !strings.HasPrefix(finest, cell) {
			return "", false
		}
	}
	return finest, finest != ""
}
