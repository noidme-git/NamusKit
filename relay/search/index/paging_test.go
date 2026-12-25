package index_test

import (
	"fmt"
	"math"
	"math/rand/v2"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// centre is the cell near: names in the paging tests.
const centre = "tdr1y4"

// publishedAt is a listing's published_at tag (NIP-99), at t.
func publishedAt(t time.Time) []string {
	return []string{"published_at", strconv.FormatInt(t.Unix(), 10)}
}

// priced is a listing's price tag, of amount.
func priced(amount string) []string {
	return []string{"price", amount, "XYZ"}
}

// orders are a search for "drill" in each order a query may ask for.
var orders = []string{"drill", "drill sort:new", "drill sort:price-asc", "drill sort:price-desc",
	"drill near:" + centre + " sort:near"}

// pagingWorld puts nine listings "drill" finds, tied in every order somewhere: three on their relevance and their
// published date alike, so their IDs order them; three published in one second; three priced alike, and those with
// no price; two in one cell, and those with none. A tenth is sold, so no query here finds it.
func pagingWorld(t *testing.T) *world {
	t.Helper()
	w := newWorld(t)
	near := place(t, centre)
	w.put(listing(1, "drill drill drill", append([][]string{publishedAt(start.Add(-2 * day)), priced("30")},
		near...)...))
	w.put(listing(2, "", []string{"title", "Drill"}, publishedAt(start), priced("10")))
	w.put(listing(3, "drill", priced("10")))
	w.put(listing(4, "drill"))
	w.put(listing(5, "drill", append([][]string{publishedAt(start.Add(-day)), priced("30")},
		place(t, "tdr1y5")...)...))
	w.put(listing(6, "", append([][]string{{"summary", "Drill"}, publishedAt(start), priced("20")}, near...)...))
	w.put(listing(7, "", []string{"location", "drill"}, publishedAt(start.Add(-3*day))))
	w.put(listing(8, "drill", priced("10")))
	w.put(listing(9, "drill and more words here", publishedAt(start)))
	w.put(listing(10, "drill", []string{"status", "sold"}))
	return w
}

// pages asks for what search finds a page at a time, from the first, as pagesFrom does.
func (w *world) pages(search string, size int64) [][]int {
	w.t.Helper()
	return w.pagesFrom(search, size, nil)
}

// pagesFrom asks for what search finds a page at a time, size to a page, from just past cursor's place (nil for the
// first page), each page after the cursor the page before gave, as a client pages: with the cursor's text in after:,
// and the clock a day on for each page. It gives each page's listing numbers, and fails the test when a page refuses,
// or the pages never end.
func (w *world) pagesFrom(search string, size int64, cursor *query.Cursor) [][]int {
	w.t.Helper()
	var pages [][]int
	for range 100 {
		text := search
		if cursor != nil {
			token, err := cursor.Encode()
			if err != nil {
				w.t.Fatalf("Encode a page's cursor: %v", err)
			}
			text += " after:" + token
		}
		page, err := w.index.Search(w.query(with(nostr.Filter{Limit: &size}, text)))
		if err != nil {
			w.t.Fatalf("Search: %v", err)
		}
		pages = append(pages, w.numbers(page.Scores))
		if page.Next == nil {
			return pages
		}
		cursor = page.Next
		w.clock.Advance(day)
	}
	w.t.Fatalf("pages of %q never end, the first %v", search, pages[:3])
	return nil
}

func TestPagesByCursorNeverRepeatOrSkipADocument(t *testing.T) {
	for _, search := range orders {
		for _, size := range []int64{1, 2, 3, 4, 8, 9, 10} {
			t.Run(fmt.Sprintf("%s, %d a page", search, size), func(t *testing.T) {
				w := pagingWorld(t)
				all := w.search(text(search))
				if len(all) != 9 {
					t.Fatalf("%q finds %v, want the nine unsold", search, all)
				}
				pages := w.pages(search, size)
				var got []int
				for n, page := range pages {
					if len(page) > int(size) || len(page) < int(size) && n < len(pages)-1 || len(page) == 0 {
						t.Errorf("page %d of %v holds %d, want %d, or fewer on the last", n+1, pages, len(page), size)
					}
					got = append(got, page...)
				}
				if !slices.Equal(got, all) {
					t.Errorf("pages %v, want %v in that order, each once", pages, all)
				}
			})
		}
	}
}

func TestAPageStartsJustAfterItsCursor(t *testing.T) {
	w := pagingWorld(t)
	page, err := w.index.Search(w.query(text("drill")))
	if err != nil {
		t.Fatalf("Search: %v", err)
	}
	all := page.Scores
	at := func(s rank.Score) query.Cursor { return query.Cursor{Score: s.Value, Published: s.Published, ID: s.ID} }
	tied := slices.IndexFunc(all, func(s rank.Score) bool { return s.ID == id(4) }) // 3, 4 and 8 tie but for IDs
	if tied < 1 || all[tied-1].ID != id(3) || all[tied+1].ID != id(8) {
		t.Fatalf("drill finds %v, want 3, 4 and 8 in a row", w.numbers(all))
	}
	between := all[tied]
	between.ID = id(5)
	tests := []struct {
		name   string
		cursor query.Cursor
		want   []rank.Score
	}{
		{"before every place", query.Cursor{Score: math.Inf(1), ID: id(0)}, all},
		{"past every place", query.Cursor{Score: math.Inf(-1), Published: math.MinInt64, ID: strings.Repeat("f", 64)},
			nil},
		{"at a listing's place: just after it", at(all[2]), all[3:]},
		{"a listing's ID and published date, whatever the value: just after the listing",
			query.Cursor{Score: math.Inf(1), Published: all[2].Published, ID: all[2].ID}, all[3:]},
		{"at the last listing's place", at(all[len(all)-1]), nil},
		{"a forged place between two tied listings' IDs", at(between), all[tied+1:]},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			token, err := test.cursor.Encode()
			if err != nil {
				t.Fatalf("Encode: %v", err)
			}
			q := w.query(text("drill after:" + token))
			page, err := w.index.Search(q)
			if err != nil {
				t.Fatalf("Search: %v", err)
			}
			if got, want := w.numbers(page.Scores), w.numbers(test.want); !slices.Equal(got, want) || page.Next != nil {
				t.Errorf("Search = %v, next %v, want %v, the last page", got, page.Next, want)
			}
			if tally, err := w.index.Count(q); err != nil || tally.Docs != len(all) {
				t.Errorf("Count = %d, %v, want %d: a cursor is no condition, so it counts every listing found",
					tally.Docs, err, len(all))
			}
		})
	}
}

func TestInNewestOrderAListingPutBetweenPagesMovesNoOther(t *testing.T) {
	w := pagingWorld(t)
	size := int64(3)
	first, err := w.index.Search(w.query(with(nostr.Filter{Limit: &size}, "drill sort:new")))
	if err != nil || first.Next == nil {
		t.Fatalf("the first page: %v, next %v", err, first.Next)
	}
	hour := start.Add(time.Hour)
	w.put(madeAt(listing(11, "drill", publishedAt(hour)), hour)) // the newest: before the cursor's place
	w.put(listing(12, "drill", publishedAt(start.Add(-10*day)))) // the oldest: after it
	var rest []int
	for _, page := range w.pagesFrom("drill sort:new", size, first.Next) {
		rest = append(rest, page...)
	}
	got := append(w.numbers(first.Scores), rest...)
	want := slices.DeleteFunc(w.search(text("drill sort:new")), func(n int) bool { return n == 11 })
	if !slices.Equal(got, want) {
		t.Errorf("pages give %v, want %v: each listing held throughout once, the older new one in its place, and "+
			"the newer one, put before the cursor's place, on no later page", got, want)
	}
}

// TestInRelevanceOrderAChangeBetweenPagesMovesNoOtherAcrossTheCursor pages a word in relevance order, a listing a
// page, and changes what the index holds between the first page and the rest. Any put or drop moves every value in
// relevance order, as BM25 weighs a word by how many of the documents held hold it, but a cursor marks its listing's
// place as that listing scores now, so the pages go on from just past it.
func TestInRelevanceOrderAChangeBetweenPagesMovesNoOtherAcrossTheCursor(t *testing.T) {
	hour := start.Add(time.Hour)
	tests := []struct {
		name   string
		extra  []nostr.Event // put before the first page, beside listings 1, 2, 3 and 5
		change func(w *world)
		want   [][]int // the pages after the first, which gives listing 1
	}{
		{"nothing", nil, func(*world) {}, [][]int{{2}, {3}}},
		{"a listing it doesn't find, put", nil, func(w *world) { w.put(listing(4, "saw")) }, [][]int{{2}, {3}}},
		{"one it doesn't find, deleted", nil,
			func(w *world) { w.mustDelete(deletion(seller, hour, []string{"e", id(5)})) }, [][]int{{2}, {3}}},
		{"one it doesn't find, expired", []nostr.Event{listing(6, "saw", expiration(hour))},
			func(w *world) { w.clock.Advance(day) }, [][]int{{2}, {3}}},
		{"one it finds, put after the cursor's place", nil,
			func(w *world) { w.put(listing(4, "drill", publishedAt(start.Add(-10*day)))) }, [][]int{{2}, {3}, {4}}},
		{"one it finds, put before it, so on no later page", nil,
			func(w *world) { w.put(madeAt(listing(4, "drill", publishedAt(hour)), hour)) }, [][]int{{2}, {3}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newWorld(t)
			w.put(listing(1, "drill", publishedAt(start)))
			w.put(listing(2, "drill", publishedAt(start.Add(-time.Second))))
			w.put(listing(3, "drill", publishedAt(start.Add(-5*day))))
			w.put(listing(5, "saw"))
			for _, event := range test.extra {
				w.put(event)
			}
			one := int64(1)
			first, err := w.index.Search(w.query(with(nostr.Filter{Limit: &one}, "drill")))
			if got := w.numbers(first.Scores); err != nil || first.Next == nil || !slices.Equal(got, []int{1}) {
				t.Fatalf("the first page: %v, %v, next %v, want [1] and a cursor", got, err, first.Next)
			}
			test.change(w)
			if got := w.pagesFrom("drill", 1, first.Next); !slices.EqualFunc(got, test.want, slices.Equal[[]int]) {
				t.Errorf("the pages after the first: %v, want %v", got, test.want)
			}
		})
	}
}

// TestPagesOfAnyListingsNeverRepeatOrSkip puts listings made up at random from fixed seeds, in every order and at
// every page size, and checks that the pages, asked one after another as the clock moves on, give what one search
// finds, in its order, each once; and that a cursor made up at random starts a page just after its place: that of the
// listing found it names by ID and published date, if any, and else the place it gives.
func TestPagesOfAnyListingsNeverRepeatOrSkip(t *testing.T) {
	const runs = 50
	for seed := range uint64(runs) {
		t.Run(strconv.FormatUint(seed, 10), func(t *testing.T) {
			r := rand.New(rand.NewPCG(seed, 1))
			w := newWorld(t)
			for n := range 5 + r.IntN(26) {
				w.put(randomListing(t, r, n+1))
			}
			search := orders[r.IntN(len(orders))]
			size := int64(1 + r.IntN(6))
			page, err := w.index.Search(w.query(text(search)))
			if err != nil {
				t.Fatalf("Search: %v", err)
			}
			all := page.Scores
			var got []int
			for _, page := range w.pages(search, size) {
				got = append(got, page...)
			}
			if want := w.numbers(all); !slices.Equal(got, want) {
				t.Fatalf("%q, %d a page: pages give %v, want %v", search, size, got, want)
			}
			cursor := randomCursor(r, all)
			token, err := cursor.Encode()
			if err != nil {
				t.Fatalf("Encode: %v", err)
			}
			after, err := w.index.Search(w.query(with(nostr.Filter{Limit: &size}, search+" after:"+token)))
			if err != nil {
				t.Fatalf("Search after a cursor: %v", err)
			}
			place := rank.Score{Value: cursor.Score, Published: cursor.Published, ID: cursor.ID}
			if named := slices.IndexFunc(all, func(s rank.Score) bool {
				return s.ID == cursor.ID && s.Published == cursor.Published
			}); named >= 0 {
				place = all[named] // a cursor that names a listing found marks its place, whatever value it gives
			}
			want := slices.DeleteFunc(slices.Clone(all), func(s rank.Score) bool { return rank.Compare(s, place) <= 0 })
			if len(want) > int(size) {
				want = want[:size]
			}
			if got, want := w.numbers(after.Scores), w.numbers(want); !slices.Equal(got, want) {
				t.Errorf("%q after %+v: %v, want %v", search, cursor, got, want)
			}
		})
	}
}

// randomListing is listing number n, made up from r: "drill" among other words in one of its fields, perhaps
// published up to a week before start, perhaps priced, perhaps placed in one of a few cells; some alike, so they tie.
func randomListing(t *testing.T, r *rand.Rand, n int) nostr.Event {
	t.Helper()
	words := []string{"drill", "drill drill", "cordless drill", "drill and a saw", "an old drill"}
	content := words[r.IntN(len(words))]
	var tags [][]string
	if r.IntN(3) == 0 {
		tags = append(tags, []string{"title", content})
		content = ""
	}
	if r.IntN(3) > 0 {
		tags = append(tags, publishedAt(start.Add(-time.Duration(r.IntN(8))*day)))
	}
	if r.IntN(3) > 0 {
		tags = append(tags, priced(strconv.Itoa(10*(1+r.IntN(4)))))
	}
	if cells := []string{centre, "tdr1y5", "tdr1yh"}; r.IntN(2) == 0 {
		tags = append(tags, place(t, cells[r.IntN(len(cells))])...)
	}
	return listing(n, content, tags...)
}

// randomCursor makes up a cursor from r: a found listing's place, that place with another ID, or a value of its own.
func randomCursor(r *rand.Rand, found []rank.Score) query.Cursor {
	if len(found) == 0 || r.IntN(4) == 0 {
		return query.Cursor{Score: r.NormFloat64() * 1e9, Published: start.Unix() - int64(r.IntN(10))*86400,
			ID: id(r.IntN(40))}
	}
	s := found[r.IntN(len(found))]
	cursor := query.Cursor{Score: s.Value, Published: s.Published, ID: s.ID}
	if r.IntN(2) == 0 {
		cursor.ID = id(r.IntN(40))
	}
	return cursor
}
