package query

import (
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Limits bound a query, so what one costs an index is known before the index reads it: the words it holds, its
// phrases' words among them, its extensions and the cells its area may take. An operator sets them in the search
// relay's profile, and the relay publishes them (Parser.Limits gives them with their defaults). A zero field keeps its
// default.
type Limits struct {
	// Words is the most words a query holds, the words an index looks up: each of its words, and each word of each
	// of its phrases, so a word in a phrase and out, or in two phrases, counts in each, and a word or a phrase given
	// again counts once. DefaultWords by default.
	Words int `json:"words"`
	// Extensions is the most key:value extensions a query holds, known or not: DefaultExtensions by default.
	Extensions int `json:"extensions"`
	// Area bounds the covering within: takes.
	Area AreaLimits `json:"area"`
}

// The limits' defaults.
const (
	// DefaultWords is the most words a query holds, its phrases' words among them, when the limits don't say.
	DefaultWords = 16
	// DefaultExtensions is the most extensions a query holds when the limits don't say.
	DefaultExtensions = 16
)

// resolved gives the limits with each zero field at its default, and refuses with ErrLimits those no query can keep.
func (l Limits) resolved() (Limits, error) {
	l.Words = orDefault(l.Words, DefaultWords)
	l.Extensions = orDefault(l.Extensions, DefaultExtensions)
	area, err := l.Area.resolved()
	if err != nil || l.Words < 1 || l.Extensions < 1 {
		return Limits{}, ErrLimits
	}
	l.Area = area
	return l, nil
}

// Parser reads search requests with one profile's word keys and limits. Make one with NewParser: the zero Parser
// refuses every request with ErrWordKeys.
type Parser struct {
	keys   WordKeys
	limits Limits
}

// NewParser makes a parser that keys words with keys and bounds each query by limits. It refuses nil keys with
// ErrWordKeys, and limits no query can keep with ErrLimits.
func NewParser(keys WordKeys, limits Limits) (Parser, error) {
	if keys == nil {
		return Parser{}, ErrWordKeys
	}
	resolved, err := limits.resolved()
	if err != nil {
		return Parser{}, err
	}
	return Parser{keys: keys, limits: resolved}, nil
}

// Limits gives the parser's limits, each zero field at its default: the values a relay publishes.
func (p Parser) Limits() Limits {
	return p.limits
}

// Parse reads a request's filter as a query. The filter's search text (NIP-50) holds words, keyed by the parser's
// WordKeys; quoted phrases, "like this", where a quote left open runs to the end of the text; and key:value
// extensions, apart by spaces. An extension's key is a lowercase ASCII letter, then lowercase letters, digits and
// hyphens, and its value holds no space or quote. The extensions it reads are:
//
//   - sort:relevance (the default), sort:new, sort:price-asc, sort:price-desc, or sort:near, which needs near:;
//   - price:min..max, with either end left out but not both, each a number: digits and an optional fraction;
//   - spec:name=value or spec:name=min..max, for one of a document's attributes, each name once;
//   - near:cell, a geohash cell whose centre is where the query looks from;
//   - within:km, a radius in kilometres around near:'s centre, a number as price's are, which needs near: and
//     becomes an Area's cells under the parser's limits;
//   - include:status, a status an index hides by default, such as sold;
//   - after:cursor, a Cursor's text.
//
// An extension whose key it doesn't know is ignored, as NIP-50 says. A name is 1 to 64 lowercase ASCII letters,
// digits, hyphens and underscores, and a spec's value as written is 1 to 64 bytes with no control character. Text
// such as "10:30" or "Sort:new", whose key isn't an extension's, is words.
//
// It refuses an extension it knows given a value it doesn't read, given twice where it takes one value, or missing
// the near: it needs, with an ExtensionError that names the extension and never its value. A filter with no search
// is a query of its conditions alone.
func (p Parser) Parse(filter nostr.Filter) (Query, error) {
	if p.keys == nil {
		return Query{}, ErrWordKeys
	}
	query := Query{Filter: filter, Sort: SortRelevance}
	query.Filter.Search = nil
	if filter.Search == nil {
		return query, nil
	}
	read := reading{
		parser:  p,
		query:   &query,
		words:   map[string]bool{},
		phrases: map[string]bool{},
		given:   map[string]bool{},
		named:   map[string]bool{},
	}
	if err := read.text(*filter.Search); err != nil {
		return Query{}, err
	}
	if err := read.finish(); err != nil {
		return Query{}, err
	}
	return query, nil
}

// reading is one Parse's state while it reads a search text.
type reading struct {
	parser     Parser
	query      *Query
	held       int             // the words the query holds, as the word limit counts them
	extensions int             // the extensions read, known or not, which the extension limit counts
	words      map[string]bool // the keys in Words
	phrases    map[string]bool // the phrases in Phrases, as phraseID gives them
	given      map[string]bool // the extensions given that take one value
	named      map[string]bool // the names of Specs and Include, as "spec:" or "include:" and the name
	radius     *float64        // within:'s radius in metres, until finish covers it
}

// text reads a search text: spaces apart, quoted phrases, and the words and extensions between them.
func (r *reading) text(text string) error {
	for text != "" {
		if first, size := utf8.DecodeRuneInString(text); unicode.IsSpace(first) {
			text = text[size:]
			continue
		}
		if text[0] == '"' {
			phrase, rest, _ := strings.Cut(text[1:], `"`)
			if err := r.phrase(phrase); err != nil {
				return err
			}
			text = rest
			continue
		}
		end := strings.IndexFunc(text, func(c rune) bool { return c == '"' || unicode.IsSpace(c) })
		if end < 0 {
			end = len(text)
		}
		token := text[:end]
		text = text[end:]
		if key, value, isExtension := splitExtension(token); isExtension {
			if err := r.extension(key, value); err != nil {
				return err
			}
			continue
		}
		for _, key := range r.parser.keys(token) {
			if err := r.word(key); err != nil {
				return err
			}
		}
	}
	return nil
}

// word adds a key to Words, once.
func (r *reading) word(key string) error {
	if key == "" || r.words[key] {
		return nil
	}
	if err := r.hold(1); err != nil {
		return err
	}
	r.words[key] = true
	r.query.Words = append(r.query.Words, key)
	return nil
}

// hold counts count more words against the word limit, and refuses them with ErrTooManyWords when they'd pass it.
func (r *reading) hold(count int) error {
	if count > r.parser.limits.Words-r.held {
		return ErrTooManyWords
	}
	r.held += count
	return nil
}

// phrase adds a quoted phrase's keys: as a phrase, once, when it has two or more, each key counted, and as a word
// when it has one.
func (r *reading) phrase(text string) error {
	var keys []string
	for _, key := range r.parser.keys(text) {
		if key != "" {
			keys = append(keys, key)
		}
	}
	switch len(keys) {
	case 0:
	case 1:
		return r.word(keys[0])
	default:
		id := phraseID(keys)
		if r.phrases[id] {
			return nil
		}
		if err := r.hold(len(keys)); err != nil {
			return err
		}
		r.phrases[id] = true
		r.query.Phrases = append(r.query.Phrases, keys)
	}
	return nil
}

// phraseID is one text for one run of keys: each key's length, a colon and the key.
func phraseID(keys []string) string {
	var id strings.Builder
	for _, key := range keys {
		id.WriteString(strconv.Itoa(len(key)))
		id.WriteByte(':')
		id.WriteString(key)
	}
	return id.String()
}

// extension reads one extension into the query, and ignores one whose key it doesn't know.
func (r *reading) extension(key, value string) error {
	if r.extensions == r.parser.limits.Extensions {
		return ErrTooManyExtensions
	}
	r.extensions++
	refuse := func(err error) error {
		return ExtensionError{Key: key, Err: err}
	}
	switch key {
	case "sort", "price", "near", "within", "after":
		if r.given[key] {
			return refuse(ErrTwice)
		}
		r.given[key] = true
	}
	switch key {
	case "sort":
		sort := Sort(value)
		if !sort.isKnown() {
			return refuse(ErrValue)
		}
		r.query.Sort = sort
	case "price":
		price, isRange := parseRange(value)
		if !isRange {
			return refuse(ErrValue)
		}
		r.query.Price = &price
	case "spec":
		spec, isSpec := parseSpec(value)
		if !isSpec {
			return refuse(ErrValue)
		}
		if r.named["spec:"+spec.Name] {
			return refuse(ErrTwice)
		}
		r.named["spec:"+spec.Name] = true
		r.query.Specs = append(r.query.Specs, spec)
	case "near":
		box, err := geohash.Decode(value)
		if err != nil {
			return refuse(ErrValue)
		}
		centre := box.Centre()
		r.query.Near = &centre
	case "within":
		kilometres, isNumber := parseNumber(value)
		if !isNumber {
			return refuse(ErrValue)
		}
		metres := kilometres * 1000
		r.radius = &metres
	case "include":
		if !isName(value) {
			return refuse(ErrValue)
		}
		if !r.named["include:"+value] {
			r.named["include:"+value] = true
			r.query.Include = append(r.query.Include, value)
		}
	case "after":
		cursor, err := ParseCursor(value)
		if err != nil {
			return refuse(err)
		}
		r.query.After = &cursor
	}
	return nil
}

// finish checks what needs near:, and covers within:'s circle.
func (r *reading) finish() error {
	if r.radius != nil {
		if r.query.Near == nil {
			return ExtensionError{Key: "within", Err: ErrNeedsNear}
		}
		area, err := NewArea(*r.query.Near, *r.radius, r.parser.limits.Area)
		if err != nil {
			return ExtensionError{Key: "within", Err: err}
		}
		r.query.Area = &area
	}
	if r.query.Sort == SortNear && r.query.Near == nil {
		return ExtensionError{Key: "sort", Err: ErrNeedsNear}
	}
	return nil
}
