package query_test

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"math"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// docRules are the shapes Parse's doc gives a search text's parts, apart from the code.
type docRules struct {
	extension, number, span, name *regexp.Regexp
}

// newDocRules compiles the rules: an extension is a key (a lowercase ASCII letter, then lowercase letters, digits and
// hyphens), a colon and a value; a number is digits and an optional fraction, of at most 32 bytes; a range is
// min..max with either end left out; a name is 1 to 64 lowercase ASCII letters, digits, hyphens and underscores.
func newDocRules() docRules {
	number := `[0-9]+(?:\.[0-9]+)?`
	return docRules{
		extension: regexp.MustCompile(`^([a-z][a-z0-9-]*):(.*)$`),
		number:    regexp.MustCompile(`^` + number + `$`),
		span:      regexp.MustCompile(`^(` + number + `)?\.\.(` + number + `)?$`),
		name:      regexp.MustCompile(`^[a-z0-9_-]{1,64}$`),
	}
}

// numberOf reads a number as the doc gives one.
func (r docRules) numberOf(text string) (float64, bool) {
	if len(text) > 32 || !r.number.MatchString(text) {
		return 0, false
	}
	number, err := strconv.ParseFloat(text, 64)
	return number, err == nil
}

// rangeOf reads min..max as the doc gives it: either end left out but not both, each a number, the lower first; an
// end left out is 0 or +Inf.
func (r docRules) rangeOf(text string) (query.Range, bool) {
	match := r.span.FindStringSubmatch(text)
	if match == nil || match[1] == "" && match[2] == "" {
		return query.Range{}, false
	}
	span := query.Range{Min: 0, Max: math.Inf(1)}
	for index, end := range []*float64{&span.Min, &span.Max} {
		if text := match[index+1]; text != "" {
			number, isNumber := r.numberOf(text)
			if !isNumber {
				return query.Range{}, false
			}
			*end = number
		}
	}
	return span, span.Min <= span.Max
}

// specOf reads name=value or name=min..max as the doc gives it: a name, and a value with ".." a range, or else 1 to 64
// bytes of text with no control character.
func (r docRules) specOf(text string) (query.Spec, bool) {
	name, value, found := strings.Cut(text, "=")
	if !found || !r.name.MatchString(name) {
		return query.Spec{}, false
	}
	if strings.Contains(value, "..") {
		span, isRange := r.rangeOf(value)
		return query.Spec{Name: name, Range: &span}, isRange
	}
	isValue := value != "" && len(value) <= 64 && utf8.ValidString(value) &&
		!strings.ContainsFunc(value, unicode.IsControl)
	return query.Spec{Name: name, Value: value}, isValue
}

// searchRead is a search text as the doc reads it: its words' keys, each once, in order; its phrases of two keys or
// more, each once, in order; the words a query holds, as the limit counts them; how many extensions it gives, known or
// not; and each known extension's values, in order.
type searchRead struct {
	words      []string
	phrases    [][]string
	held       int
	extensions int
	values     map[string][]string
}

// knownExtensions are the extensions Parse reads.
var knownExtensions = []string{"sort", "price", "spec", "near", "within", "include", "after"}

// readSearch reads text as the doc gives a search text: parts apart by spaces; a quote opens a phrase that runs to the
// next quote or to the text's end; between them, runs of other characters, each an extension when it has a key and a
// colon, and else words, keyed by lowerWords, as is a phrase.
func readSearch(rules docRules, text string) searchRead {
	read := searchRead{values: map[string][]string{}}
	words, phrases := map[string]bool{}, map[string]bool{}
	word := func(key string) {
		if !words[key] {
			words[key] = true
			read.words = append(read.words, key)
			read.held++
		}
	}
	for text != "" {
		first, size := utf8.DecodeRuneInString(text)
		switch {
		case unicode.IsSpace(first):
			text = text[size:]
		case first == '"':
			var phrase string
			phrase, text, _ = strings.Cut(text[1:], `"`)
			switch keys := lowerWords(phrase); len(keys) {
			case 0:
			case 1:
				word(keys[0])
			default:
				if id := strings.Join(keys, " "); !phrases[id] {
					phrases[id] = true
					read.phrases = append(read.phrases, keys)
					read.held += len(keys)
				}
			}
		default:
			end := strings.IndexFunc(text, func(c rune) bool { return c == '"' || unicode.IsSpace(c) })
			if end < 0 {
				end = len(text)
			}
			token := text[:end]
			text = text[end:]
			if match := rules.extension.FindStringSubmatch(token); match != nil {
				read.extensions++
				if slices.Contains(knownExtensions, match[1]) {
					read.values[match[1]] = append(read.values[match[1]], match[2])
				}
				continue
			}
			for _, key := range lowerWords(token) {
				word(key)
			}
		}
	}
	return read
}

// expectQuery is the query the doc says a search text read so gives, and every refusal of it the doc names: a
// refusal Parse gives must be one of them, and with none, Parse must give the query.
func expectQuery(rules docRules, limits query.Limits, filter nostr.Filter, read searchRead) (query.Query, []error) {
	want := query.Query{Filter: filter, Words: read.words, Phrases: read.phrases, Sort: query.SortRelevance}
	want.Filter.Search = nil
	var refusals []error
	refuse := func(key string, err error) {
		refusals = append(refusals, query.ExtensionError{Key: key, Err: err})
	}
	if read.held > limits.Words {
		refusals = append(refusals, query.ErrTooManyWords)
	}
	if read.extensions > limits.Extensions {
		refusals = append(refusals, query.ErrTooManyExtensions)
	}
	for _, key := range []string{"sort", "price", "near", "within", "after"} {
		if len(read.values[key]) > 1 {
			refuse(key, query.ErrTwice)
		}
	}
	for _, value := range read.values["sort"] {
		if want.Sort = query.Sort(value); !slices.Contains([]query.Sort{query.SortRelevance, query.SortNew,
			query.SortPriceAscending, query.SortPriceDescending, query.SortNear}, want.Sort) {
			refuse("sort", query.ErrValue)
		}
	}
	for _, value := range read.values["price"] {
		if price, isRange := rules.rangeOf(value); isRange {
			want.Price = &price
		} else {
			refuse("price", query.ErrValue)
		}
	}
	for _, value := range read.values["spec"] {
		spec, isSpec := rules.specOf(value)
		switch {
		case !isSpec:
			refuse("spec", query.ErrValue)
		case slices.ContainsFunc(want.Specs, func(s query.Spec) bool { return s.Name == spec.Name }):
			refuse("spec", query.ErrTwice)
		default:
			want.Specs = append(want.Specs, spec)
		}
	}
	for _, value := range read.values["near"] {
		if box, err := geohash.Decode(value); err == nil {
			centre := box.Centre()
			want.Near = &centre
		} else {
			refuse("near", query.ErrValue)
		}
	}
	for _, value := range read.values["include"] {
		if !rules.name.MatchString(value) {
			refuse("include", query.ErrValue)
		} else if !slices.Contains(want.Include, value) {
			want.Include = append(want.Include, value)
		}
	}
	for _, value := range read.values["after"] {
		if cursor, err := query.ParseCursor(value); err == nil {
			want.After = &cursor
		} else {
			refuse("after", query.ErrCursor)
		}
	}
	for _, value := range read.values["within"] {
		kilometres, isNumber := rules.numberOf(value)
		switch {
		case !isNumber:
			refuse("within", query.ErrValue)
		case want.Near == nil:
			refuse("within", query.ErrNeedsNear)
		default:
			area, err := query.NewArea(*want.Near, kilometres*1000, limits.Area)
			if err != nil {
				refuse("within", err)
			}
			want.Area = &area
		}
	}
	if want.Sort == query.SortNear && want.Near == nil {
		refuse("sort", query.ErrNeedsNear)
	}
	return want, refusals
}

// FuzzParse reads any text as a request's search and holds Parse to its doc, apart from the code: readSearch and
// expectQuery read the text as the doc gives it, and Parse gives the query they expect when the doc names no refusal
// of it, and else one of the refusals it names, rendered with the extension's key and never its value
// (checkRefusal). A query it gives shows as counts alone (checkShown), and an extension it doesn't know changes
// nothing. Its seeds hold every text the unit tables read, and hand-made ones at the limits.
func FuzzParse(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(numbered("w", 17)), []byte(numbered("include:s", 17)),
		[]byte(numbered("lang:x", 16)+" w"), []byte(chained(9)), []byte(`"a b" "b a" "a a" "b b" "a a b" "a b a" a b`),
		[]byte("near:tdr1wx within:99999999999999999999999999999999"), []byte("spec:a=b=c spec:é=1 \u00a0sort:new"))
	parser, err := query.NewParser(lowerWords, query.Limits{})
	if err != nil {
		f.Fatal(err)
	}
	rules, limits := newDocRules(), parser.Limits()
	f.Fuzz(func(t *testing.T, data []byte) {
		search := string(data)
		filter := nostr.Filter{Kinds: []nostr.Kind{30402}, Search: &search}
		got, err := parser.Parse(filter)
		want, refusals := expectQuery(rules, limits, filter, readSearch(rules, search))
		switch {
		case err != nil:
			checkRefusal(t, err, refusals)
		case len(refusals) > 0:
			t.Errorf("Parse took a text the doc refuses with %v", refusals)
		case !reflect.DeepEqual(got, want):
			t.Errorf("Parse:\n got %#v\nwant %#v", fields(got), fields(want))
		default:
			checkShown(t, got)
			checkIgnoresUnknown(t, rules, parser, filter, want)
		}
	})
}

// checkIgnoresUnknown holds Parse to its doc's word on an extension it doesn't know, which it ignores: with one more
// after the text, within the limit and outside any phrase, the query is the one without it.
func checkIgnoresUnknown(t *testing.T, rules docRules, parser query.Parser, filter nostr.Filter, want query.Query) {
	t.Helper()
	search := *filter.Search + " x-unknown:1"
	if strings.Count(search, `"`)%2 == 1 || readSearch(rules, search).extensions > parser.Limits().Extensions {
		return
	}
	filter.Search = &search
	if got, err := parser.Parse(filter); err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("an extension Parse doesn't know changed the query: %#v, %v", fields(got), err)
	}
}

// checkRefusal holds a refusal of Parse's to its doc: one the doc names of the text, ErrTooManyWords or
// ErrTooManyExtensions alone, or an ExtensionError of a known key and one of the package's errors (or geohash's, from
// NewArea), which renders as that error and the key, never the value.
func checkRefusal(t *testing.T, err error, refusals []error) {
	t.Helper()
	var refusal query.ExtensionError
	switch {
	case err == query.ErrTooManyWords || err == query.ErrTooManyExtensions:
		if !slices.Contains(refusals, err) {
			t.Errorf("Parse refused with %v; the doc refuses the text with %v", err, refusals)
		}
	case !errors.As(err, &refusal) || !slices.Contains(knownExtensions, refusal.Key) ||
		!slices.Contains([]error{query.ErrValue, query.ErrTwice, query.ErrNeedsNear, query.ErrTooWide,
			query.ErrCursor, geohash.ErrPoint, geohash.ErrRadius}, refusal.Err) ||
		err.Error() != refusal.Err.Error()+" ("+refusal.Key+":)":
		t.Errorf("Parse refused with %v, which isn't a refusal the doc gives", err)
	case !slices.ContainsFunc(refusals, func(e error) bool { return e == error(refusal) }):
		t.Errorf("Parse refused with %v; the doc refuses the text with %v", err, refusals)
	}
}

// checkShown holds a query's String, Format and MarshalText to their doc: each gives the counts String writes, the
// sort or "other", how many words, phrases, specs, statuses, cells, kinds, authors, IDs and tag values it holds, and
// whether it gives a price, a centre and a cursor, and nothing else.
func checkShown(t *testing.T, q query.Query) {
	t.Helper()
	cells, tags := 0, 0
	if q.Area != nil {
		cells = len(q.Area.Cells)
	}
	for _, values := range q.Filter.Tags {
		tags += len(values)
	}
	given := map[bool]int{true: 1}
	want := fmt.Sprintf("query(sort=%s words=%d phrases=%d specs=%d includes=%d cells=%d kinds=%d authors=%d ids=%d "+
		"tags=%d price=%d near=%d after=%d)", q.Sort, len(q.Words), len(q.Phrases), len(q.Specs), len(q.Include), cells,
		len(q.Filter.Kinds), len(q.Filter.Authors), len(q.Filter.IDs), tags, given[q.Price != nil], given[q.Near != nil],
		given[q.After != nil])
	text, _ := q.MarshalText()
	for _, shown := range []string{q.String(), string(text), fmt.Sprintf("%v", q), fmt.Sprintf("%+v", q),
		fmt.Sprintf("%#v", q), fmt.Sprintf("%s", q), fmt.Sprintf("%q", q), fmt.Sprintf("%d", q)} {
		if shown != want {
			t.Errorf("a query shows as %q; want its counts alone, %q", shown, want)
		}
	}
}

// FuzzParseCursor reads any text as a cursor's and holds ParseCursor to its doc, apart from the code: the text is
// base64url, without padding, as base64url writes those bytes, of 49 bytes, a version byte (1), a score as an IEEE 754
// double that isn't NaN and a published date as a signed integer, both big-endian, and an ID's 32 bytes; any other
// text is ErrCursor alone. A cursor it reads holds those values, and Encode writes it back as the text. Its seeds hold
// every text the unit tables read.
func FuzzParseCursor(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, data []byte) {
		text := string(data)
		cursor, err := query.ParseCursor(text)
		raw, decodeErr := base64.RawURLEncoding.DecodeString(text)
		isCursor := decodeErr == nil && base64.RawURLEncoding.EncodeToString(raw) == text && len(raw) == 49 &&
			raw[0] == 1 && !math.IsNaN(math.Float64frombits(binary.BigEndian.Uint64(raw[1:9])))
		if !isCursor {
			if err != query.ErrCursor || cursor != (query.Cursor{}) {
				t.Errorf("ParseCursor of a text that isn't a cursor's: %+v, %v; want ErrCursor alone", cursor, err)
			}
			return
		}
		if err != nil || math.Float64bits(cursor.Score) != binary.BigEndian.Uint64(raw[1:9]) ||
			cursor.Published != int64(binary.BigEndian.Uint64(raw[9:17])) || cursor.ID != hex.EncodeToString(raw[17:]) {
			t.Fatalf("ParseCursor: %+v, %v; want the cursor its 49 bytes hold", cursor, err)
		}
		if encoded, err := cursor.Encode(); err != nil || encoded != text {
			t.Errorf("Encode wrote %q, %v; want the text it was read from", encoded, err)
		}
	})
}
