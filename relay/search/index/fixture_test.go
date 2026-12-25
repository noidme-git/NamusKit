package index_test

import (
	"fmt"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// listingKind is NIP-99's classified listing, the kind of every test's documents.
const listingKind nostr.Kind = 30402

// namespace is a made-up catalogue's label namespace.
const namespace = "shop"

// day is a day.
const day = 24 * time.Hour

// start is when every test's clock starts.
var start = time.Date(2026, time.January, 1, 0, 0, 0, 0, time.UTC)

// seller is the made-up key of a test's listings unless it names another: an index checks no signature.
var seller = key(1)

// key is a made-up public key: n's two hex digits, 32 times.
func key(n byte) string {
	return strings.Repeat(fmt.Sprintf("%02x", n), 32)
}

// id is listing number n's event ID: n in hex, as 64 lowercase hex digits.
func id(n int) string {
	return fmt.Sprintf("%064x", n)
}

// keys stands in for relay/fold's keys, as the doc and query packages' tests do: lower case, split at anything but
// a letter or a digit. A world's builder and parser key words with it alike, as a search relay gives both one key
// function.
func keys(text string) []string {
	return strings.FieldsFunc(strings.ToLower(text), func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r)
	})
}

// listing is listing number n: a classified listing by seller at the address item-n, its version made at start, with
// content and tags.
func listing(n int, content string, tags ...[]string) nostr.Event {
	return nostr.Event{ID: id(n), PubKey: seller, CreatedAt: start.Unix(), Kind: listingKind,
		Tags: append([][]string{{"d", "item-" + strconv.Itoa(n)}}, tags...), Content: content}
}

// madeAt is event, its version made at t.
func madeAt(event nostr.Event, t time.Time) nostr.Event {
	event.CreatedAt = t.Unix()
	return event
}

// version is event as another version of its listing, at the same address: one with its own ID, eventID's, made at
// made.
func version(event nostr.Event, eventID int, made time.Time) nostr.Event {
	event.ID = id(eventID)
	event.CreatedAt = made.Unix()
	return event
}

// madeBy is event, made by author.
func madeBy(event nostr.Event, author string) nostr.Event {
	event.PubKey = author
	return event
}

// place is the g tags of cell and of every cell holding it, from length 3 up, as a listing gives its place.
func place(t *testing.T, cell string) [][]string {
	t.Helper()
	chain, err := geohash.Chain(cell, 3)
	if err != nil {
		t.Fatalf("Chain(%q): %v", cell, err)
	}
	var tags [][]string
	for _, held := range chain {
		tags = append(tags, []string{"g", held})
	}
	return tags
}

// text is a filter with search text alone.
func text(search string) nostr.Filter {
	return nostr.Filter{Search: &search}
}

// with is filter with search text.
func with(filter nostr.Filter, search string) nostr.Filter {
	filter.Search = &search
	return filter
}

// params are a listings search's ranking parameters, as the listings template gives them.
func params() rank.Params {
	return rank.Params{
		Weights: map[doc.Field]float64{doc.Title: 3, doc.Summary: 2, doc.Content: 1, doc.Location: 1,
			doc.Attributes: 1},
		K1:       1.2,
		B:        0.75,
		HalfLife: config.Duration(14 * day),
		Orders:   []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest},
	}
}

// world is one test's index, with the builder that makes its documents, the parser that reads its queries, and the
// manual clock it runs on.
type world struct {
	t       *testing.T
	clock   *testkit.ManualClock
	builder doc.Builder
	parser  query.Parser
	index   *index.Index
}

// roomy are limits no test's index meets, but those that test a limit.
func roomy() index.Limits {
	return index.Limits{Docs: 1000, Tombstones: 1000, Postings: 1000}
}

// newWorld makes an empty index with roomy limits, as newWorldWith makes one.
func newWorld(t *testing.T) *world {
	t.Helper()
	return newWorldWith(t, roomy())
}

// newWorldWith makes an empty index with limits on a manual clock at start, with a builder of listings that hides
// sold ones, failing the test when any part can't be made.
func newWorldWith(t *testing.T, limits index.Limits) *world {
	t.Helper()
	builder, err := doc.NewBuilder(doc.Spec{Kinds: []nostr.Kind{listingKind}, Hide: []string{"sold"}}, namespace, keys)
	if err != nil {
		t.Fatalf("doc.NewBuilder: %v", err)
	}
	parser, err := query.NewParser(keys, query.Limits{})
	if err != nil {
		t.Fatalf("query.NewParser: %v", err)
	}
	ranker, err := rank.New(params())
	if err != nil {
		t.Fatalf("rank.New: %v", err)
	}
	clock := testkit.NewManualClock(start)
	x, err := index.New(ranker, limits, clock.Now)
	if err != nil {
		t.Fatalf("index.New: %v", err)
	}
	return &world{t: t, clock: clock, builder: builder, parser: parser, index: x}
}

// put indexes event's document, failing the test when the builder skips it, and gives what the index did.
func (w *world) put(event nostr.Event) index.Outcome {
	w.t.Helper()
	d, err := w.builder.Doc(event)
	if err != nil {
		w.t.Fatalf("Doc(%s): %v", event.ID, err)
	}
	return w.index.Put(d)
}

// query reads filter with the world's parser, failing the test when it refuses it.
func (w *world) query(filter nostr.Filter) query.Query {
	w.t.Helper()
	q, err := w.parser.Parse(filter)
	if err != nil {
		w.t.Fatalf("Parse: %v", err)
	}
	return q
}

// search gives the listing numbers of what filter finds, in their order, after checking that Count counts them,
// failing the test when either refuses it.
func (w *world) search(filter nostr.Filter) []int {
	w.t.Helper()
	q := w.query(filter)
	page, err := w.index.Search(q)
	if err != nil {
		w.t.Fatalf("Search: %v", err)
	}
	found := w.numbers(page.Scores)
	tally, err := w.index.Count(q)
	if err != nil {
		w.t.Fatalf("Count: %v", err)
	}
	if tally.Docs != len(found) && filter.Limit == nil {
		w.t.Errorf("Count = %d, but Search found %d", tally.Docs, len(found))
	}
	return found
}

// numbers gives the listing numbers of the documents scores name, in their order, failing the test at an ID that
// isn't a listing's.
func (w *world) numbers(scores []rank.Score) []int {
	w.t.Helper()
	var found []int
	for _, score := range scores {
		n, err := strconv.ParseInt(score.ID, 16, 64)
		if err != nil {
			w.t.Fatalf("Search gave %q, not a listing's ID", score.ID)
		}
		found = append(found, int(n))
	}
	return found
}
