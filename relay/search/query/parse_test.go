package query_test

import (
	"errors"
	"math"
	"reflect"
	"strings"
	"testing"
	"unicode"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// lowerWords keys words as a stand-in for relay/fold: lower case, split at anything but a letter or a digit.
func lowerWords(text string) []string {
	return strings.FieldsFunc(strings.ToLower(text), func(c rune) bool {
		return !unicode.IsLetter(c) && !unicode.IsDigit(c)
	})
}

// newParser makes a parser with lowerWords and the limits given, and fails the test if it can't.
func newParser(t *testing.T, limits query.Limits) query.Parser {
	t.Helper()
	parser, err := query.NewParser(lowerWords, limits)
	if err != nil {
		t.Fatalf("NewParser: %v", err)
	}
	return parser
}

// searching is a filter with only a search text.
func searching(text string) nostr.Filter {
	return nostr.Filter{Search: &text}
}

// tdr1wxCentre is the middle of the cell tdr1wx, decoded by an independent geohash reader.
var tdr1wxCentre = geohash.Point{Latitude: 12.96112060546875, Longitude: 77.6348876953125}

// sampleCursor is a cursor and its text, from TestCursorFormat.
const sampleCursorText = "AUApAAAAAAAAAAAAAGdp_8Crq6urq6urq6urq6urq6urq6urq6urq6urq6urq6urqw"

func TestParseReadsTheSearchText(t *testing.T) {
	tests := []struct {
		name   string
		search string
		want   query.Query // its Filter is left out: TestParseKeepsTheFilter checks it
	}{
		{"words", "red bike", query.Query{Words: []string{"red", "bike"}}},
		{"a word given twice, in two cases", "Bike BIKE bike", query.Query{Words: []string{"bike"}}},
		{"the keys of one word", "e-bike", query.Query{Words: []string{"e", "bike"}}},
		{"spaces of any kind", " red\tbike  ", query.Query{Words: []string{"red", "bike"}}},
		{"a phrase and a word", `"red bike" helmet`,
			query.Query{Words: []string{"helmet"}, Phrases: [][]string{{"red", "bike"}}}},
		{"a phrase given twice", `"red bike" "Red Bike"`, query.Query{Phrases: [][]string{{"red", "bike"}}}},
		{"a phrase of one word", `"bike" bike`, query.Query{Words: []string{"bike"}}},
		{"an empty phrase", `"" bike`, query.Query{Words: []string{"bike"}}},
		{"a quote left open", `24" monitor stand`,
			query.Query{Words: []string{"24"}, Phrases: [][]string{{"monitor", "stand"}}}},
		{"a quote against a word", `bike"red frame"`,
			query.Query{Words: []string{"bike"}, Phrases: [][]string{{"red", "frame"}}}},
		{"an extension in a phrase is words", `"sort:new"`, query.Query{Phrases: [][]string{{"sort", "new"}}}},
		{"text whose key isn't an extension's", "10:30 Sort:new :x",
			query.Query{Words: []string{"10", "30", "sort", "new", "x"}}},
		{"sort:new", "bike sort:new", query.Query{Words: []string{"bike"}, Sort: query.SortNew}},
		{"sort:relevance", "sort:relevance", query.Query{}},
		{"sort:price-asc", "sort:price-asc", query.Query{Sort: query.SortPriceAscending}},
		{"sort:price-desc", "sort:price-desc", query.Query{Sort: query.SortPriceDescending}},
		{"sort:near", "sort:near near:tdr1wx", query.Query{Sort: query.SortNear, Near: &tdr1wxCentre}},
		{"a price range", "price:1000..5000", query.Query{Price: &query.Range{Min: 1000, Max: 5000}}},
		{"a price with fractions", "price:99.5..100.25", query.Query{Price: &query.Range{Min: 99.5, Max: 100.25}}},
		{"a price with no lower end", "price:..5000", query.Query{Price: &query.Range{Min: 0, Max: 5000}}},
		{"a price with no upper end", "price:1000..",
			query.Query{Price: &query.Range{Min: 1000, Max: math.Inf(1)}}},
		{"one price", "price:500..500", query.Query{Price: &query.Range{Min: 500, Max: 500}}},
		{"specs", "spec:fuel=Diesel spec:year=2010..2015 spec:km=..50000",
			query.Query{Specs: []query.Spec{
				{Name: "fuel", Value: "Diesel"},
				{Name: "year", Range: &query.Range{Min: 2010, Max: 2015}},
				{Name: "km", Range: &query.Range{Min: 0, Max: 50000}},
			}}},
		{"near: alone", "near:tdr1wx", query.Query{Near: &tdr1wxCentre}},
		{"near: and within:0", "near:tdr1wx within:0", query.Query{
			Near: &tdr1wxCentre,
			Area: &query.Area{Centre: tdr1wxCentre, Radius: 0, Cells: []string{"tdr1wx"}},
		}},
		{"within: before near:", "within:0 near:tdr1wx", query.Query{
			Near: &tdr1wxCentre,
			Area: &query.Area{Centre: tdr1wxCentre, Radius: 0, Cells: []string{"tdr1wx"}},
		}},
		{"include:sold", "include:sold", query.Query{Include: []string{"sold"}}},
		{"statuses, one given twice", "include:sold include:reserved include:sold",
			query.Query{Include: []string{"sold", "reserved"}}},
		{"after:", "after:" + sampleCursorText,
			query.Query{After: &query.Cursor{Score: 12.5, Published: 1_735_000_000, ID: sampleID}}},
		{"extensions it doesn't know", "bike lang:en domain:example.com nsfw:false x-y:1",
			query.Query{Words: []string{"bike"}}},
		{"an empty text", "", query.Query{}},
		{"spaces only", "   ", query.Query{}},
	}
	parser := newParser(t, query.Limits{})
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(test.search))
			got, err := parser.Parse(searching(test.search))
			if err != nil {
				t.Fatalf("Parse(%q): %v", test.search, err)
			}
			want := test.want
			want.Filter = nostr.Filter{}
			if want.Sort == "" {
				want.Sort = query.SortRelevance
			}
			if !reflect.DeepEqual(got, want) {
				t.Errorf("Parse(%q):\n got %#v\nwant %#v", test.search, fields(got), fields(want))
			}
		})
	}
}

// fields gives a query's fields for a failure's message, which a query's own formatting never shows.
func fields(q query.Query) []any {
	return []any{q.Filter, q.Words, q.Phrases, q.Sort, q.Price, q.Specs, q.Near, q.Area, q.Include, q.After}
}

// within: becomes the cells of the finest length that cover its circle under the limits, the centre's own first.
func TestParseCoversWithin(t *testing.T) {
	parser := newParser(t, query.Limits{})
	testkit.CheckSeeds(t, "FuzzParse", []byte("near:tdr1wx within:2.5"))
	got, err := parser.Parse(searching("near:tdr1wx within:2.5"))
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	if got.Area == nil || got.Area.Radius != 2500 || got.Area.Centre != tdr1wxCentre {
		t.Fatalf("Parse gave the area %v, want a circle of 2500 m around tdr1wx's centre", got.Area)
	}
	if len(got.Area.Cells) > 64 || got.Area.Cells[0] != "tdr1wx" {
		t.Errorf("Parse gave %d cells starting %q, want at most 64 starting with tdr1wx",
			len(got.Area.Cells), got.Area.Cells[0])
	}
}

// The filter's conditions still apply: Parse keeps them as they are, with the search taken out.
func TestParseKeepsTheFilter(t *testing.T) {
	since, until, limit, search := int64(10), int64(20), int64(5), "bike"
	filter := nostr.Filter{
		Authors: []string{sampleID},
		Kinds:   []nostr.Kind{30402},
		Tags:    map[string][]string{"t": {"cycles"}, "g": {"tdr1w"}, "l": {"year:2015"}},
		Since:   &since,
		Until:   &until,
		Limit:   &limit,
		Search:  &search,
	}
	testkit.CheckSeeds(t, "FuzzParse", []byte(search))
	got, err := newParser(t, query.Limits{}).Parse(filter)
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	want := filter
	want.Search = nil
	if !reflect.DeepEqual(got.Filter, want) || !reflect.DeepEqual(got.Words, []string{"bike"}) {
		t.Errorf("Parse kept the filter %#v and words %v, want %#v and [bike]", got.Filter, got.Words, want)
	}
	if filter.Search == nil || *filter.Search != "bike" {
		t.Errorf("Parse changed the caller's filter")
	}
	plain, err := newParser(t, query.Limits{}).Parse(nostr.Filter{Kinds: []nostr.Kind{1}})
	if err != nil || !reflect.DeepEqual(plain, query.Query{Filter: nostr.Filter{Kinds: []nostr.Kind{1}},
		Sort: query.SortRelevance}) {
		t.Errorf("Parse of a filter with no search: %#v, %v; want its conditions alone", fields(plain), err)
	}
}

// An extension Parse knows is refused when it can't read the value, when it's given twice where it takes one value,
// or when it needs a near: the query leaves out. The refusal names the extension, and never its value.
func TestParseRefuses(t *testing.T) {
	tests := []struct {
		search string
		key    string
		want   error
	}{
		{"sort:best", "sort", query.ErrValue},
		{"sort:", "sort", query.ErrValue},
		{"sort:New", "sort", query.ErrValue},
		{"sort:near", "sort", query.ErrNeedsNear},
		{"sort:new sort:new", "sort", query.ErrTwice},
		{"price:abc", "price", query.ErrValue},
		{"price:..", "price", query.ErrValue},
		{"price:1000", "price", query.ErrValue},
		{"price:5..1", "price", query.ErrValue},
		{"price:-1..5", "price", query.ErrValue},
		{"price:1e3..", "price", query.ErrValue},
		{"price:.5..1", "price", query.ErrValue},
		{"price:1...2", "price", query.ErrValue},
		{"price:1..2..3", "price", query.ErrValue},
		{"price:" + strings.Repeat("9", 33) + "..", "price", query.ErrValue},
		{"price:1..2 price:3..4", "price", query.ErrTwice},
		{"spec:fuel", "spec", query.ErrValue},
		{"spec:=diesel", "spec", query.ErrValue},
		{"spec:Fuel=diesel", "spec", query.ErrValue},
		{"spec:fuel=", "spec", query.ErrValue},
		{"spec:year=2015..2010", "spec", query.ErrValue},
		{"spec:fuel=" + strings.Repeat("d", 65), "spec", query.ErrValue},
		{"spec:" + strings.Repeat("n", 65) + "=x", "spec", query.ErrValue},
		{"spec:fuel=\u0007", "spec", query.ErrValue},
		{"spec:fuel=diesel spec:fuel=petrol", "spec", query.ErrTwice},
		{"near:", "near", query.ErrValue},
		{"near:TDR1WX", "near", query.ErrValue},
		{"near:tdr1wa", "near", query.ErrValue},
		{"near:tdr1wxtdr1wxt", "near", query.ErrValue},
		{"near:tdr1wx near:tdr1wy", "near", query.ErrTwice},
		{"within:2.5", "within", query.ErrNeedsNear},
		{"near:tdr1wx within:", "within", query.ErrValue},
		{"near:tdr1wx within:-1", "within", query.ErrValue},
		{"near:tdr1wx within:two", "within", query.ErrValue},
		{"near:tdr1wx within:1e3", "within", query.ErrValue},
		{"near:tdr1wx within:5000", "within", query.ErrTooWide},
		{"near:tdr1wx within:1 within:2", "within", query.ErrTwice},
		{"include:", "include", query.ErrValue},
		{"include:Sold", "include", query.ErrValue},
		{"after:", "after", query.ErrCursor},
		{"after:" + sampleCursorText[:65], "after", query.ErrCursor},
		{"after:" + sampleCursorText + " after:" + sampleCursorText, "after", query.ErrTwice},
	}
	parser := newParser(t, query.Limits{})
	for _, test := range tests {
		t.Run(test.search, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(test.search))
			got, err := parser.Parse(searching(test.search))
			var refusal query.ExtensionError
			if !errors.As(err, &refusal) || refusal.Key != test.key || !errors.Is(err, test.want) {
				t.Fatalf("Parse(%q) = %#v, %v; want an ExtensionError for %s: with %v",
					test.search, fields(got), err, test.key, test.want)
			}
			// A value of five bytes or more, so the words of the refusal itself ("near:") don't count.
			if value := strings.TrimPrefix(strings.Fields(test.search)[0], test.key+":"); len(value) >= 5 &&
				strings.Contains(err.Error(), value) {
				t.Errorf("the refusal %q repeats the value %q", err, value)
			}
		})
	}
}

// NewParser needs a way to key words, and the zero Parser refuses every request.
func TestParserNeedsWordKeys(t *testing.T) {
	if _, err := query.NewParser(nil, query.Limits{}); !errors.Is(err, query.ErrWordKeys) {
		t.Errorf("NewParser with no word keys: %v, want ErrWordKeys", err)
	}
	if _, err := (query.Parser{}).Parse(searching("bike")); !errors.Is(err, query.ErrWordKeys) {
		t.Errorf("the zero Parser's Parse: %v, want ErrWordKeys", err)
	}
	if _, err := query.NewParser(lowerWords, query.Limits{Area: query.AreaLimits{Cells: -1}}); !errors.Is(err,
		query.ErrLimits) {
		t.Errorf("NewParser with limits no covering keeps: %v, want ErrLimits", err)
	}
}

// A forged after: only moves the page: the query is the one without it, but for where its page starts. Nothing a
// client writes in a cursor lifts the limit, widens the filter, changes the sort or shows a hidden status.
func TestAForgedCursorOnlyMovesThePage(t *testing.T) {
	limit := int64(20)
	request := func(search string) nostr.Filter {
		return nostr.Filter{Kinds: []nostr.Kind{30402}, Limit: &limit, Search: &search}
	}
	parser := newParser(t, query.Limits{})
	testkit.CheckSeeds(t, "FuzzParse", []byte("bike sort:new"))
	plain, err := parser.Parse(request("bike sort:new"))
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	tests := []struct {
		name   string
		forged string
		want   query.Cursor
	}{
		{"before every result", token(1, math.Inf(-1), 0, strings.Repeat("0", 64)),
			query.Cursor{Score: math.Inf(-1), ID: strings.Repeat("0", 64)}},
		{"past every result", token(1, math.MaxFloat64, math.MaxInt64, strings.Repeat("f", 64)),
			query.Cursor{Score: math.MaxFloat64, Published: math.MaxInt64, ID: strings.Repeat("f", 64)}},
		{"a date before 1970", token(1, 2, -1, sampleID), query.Cursor{Score: 2, Published: -1, ID: sampleID}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte("bike sort:new after:"+test.forged))
			got, err := parser.Parse(request("bike sort:new after:" + test.forged))
			if err != nil {
				t.Fatalf("Parse: %v", err)
			}
			want := plain
			want.After = &test.want
			if !reflect.DeepEqual(got, want) {
				t.Errorf("with a forged cursor:\n got %#v\nwant %#v", fields(got), fields(want))
			}
		})
	}
}
