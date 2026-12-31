package catalogue

import (
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What Parse refuses a catalogue with, beside strict's own problems. None repeats a value.
const (
	// UnknownFormat is a "v" other than 1, the one format this package reads.
	UnknownFormat strict.Problem = "a catalogue format other than 1"
	// NotAVersion is a "version" that isn't a whole number from 1, or none.
	NotAVersion strict.Problem = "no version, or one below 1"
	// Stale is a version older than the one its reader has in force.
	Stale strict.Problem = "a version older than the one in force"
	// BadName is a namespace, an attribute's name, a category's ID, a value, a risk flag or a legal tag that isn't
	// written as its kind is: see Parse.
	BadName strict.Problem = "a name that isn't written as its kind is"
	// Repeated is a category, an attribute, a value, a bucket, a band's currency, a price band, a flag or a legal tag
	// given twice, or an attribute a category's ancestor gives already.
	Repeated strict.Problem = "given twice"
	// Reserved is an attribute named as a price's labels are, "price".
	Reserved strict.Problem = "a name kept for a price's labels"
	// BadPriceBand is a price band's floor that isn't an amount (as nip99.ParseAmount reads one) written as a label
	// writes it: with no zero ending its decimals.
	BadPriceBand strict.Problem = "a price band that isn't an amount with no zero ending its decimals"
	// UnknownType is an attribute's type other than enum, int, year, bucket and flag.
	UnknownType strict.Problem = "a type other than enum, int, year, bucket and flag"
	// WrongSettings are an attribute's settings its type doesn't take, or lacks: see Parse.
	WrongSettings strict.Problem = "settings the attribute's type doesn't take"
	// UnknownParent is a category's parent no category is.
	UnknownParent strict.Problem = "a parent the catalogue doesn't have"
	// Cycle is a category that is its own ancestor.
	Cycle strict.Problem = "a category that is its own ancestor"
	// TooDeep is a category more than 16 levels from the top, or in a cycle longer than that.
	TooDeep strict.Problem = "a category more than 16 levels deep"
	// UnknownAttribute is a category's attribute no attribute is.
	UnknownAttribute strict.Problem = "an attribute the catalogue doesn't have"
	// BadPrice is a category's price need other than required, optional and none.
	BadPrice strict.Problem = "a price need other than required, optional and none"
	// BadBand is a band whose amounts aren't plain decimals, whose min is above its max, or in a category that takes
	// no price.
	BadBand strict.Problem = "a band that isn't two amounts, the lower first, for a category with a price"
	// NoCategories is a catalogue with no category.
	NoCategories strict.Problem = "no categories"
)

// maxDepth is the most levels a category may be from the top, itself included.
const maxDepth = 16

// The longest names may be, in bytes.
const (
	longestName  = 64  // an attribute's, a flag's or a legal tag's
	longestValue = 128 // a category's ID, a namespace or a value
)

// document is a catalogue as strict reads it.
type document struct {
	V          format           `json:"v"`
	Version    int              `json:"version"`
	Namespace  string           `json:"namespace"`
	PriceBands *[]string        `json:"priceBands"` // nil when it names none
	Attributes []attributeEntry `json:"attributes"`
	Categories []categoryEntry  `json:"categories"`
}

// format is a catalogue's format, which Parse reads only as 1.
type format int

// UnmarshalJSON reads the format, and refuses any but 1 with UnknownFormat.
func (f *format) UnmarshalJSON(data []byte) error {
	if string(data) != "1" {
		return UnknownFormat
	}
	*f = 1
	return nil
}

// attributeEntry is one attribute as a catalogue gives it.
type attributeEntry struct {
	Name    string        `json:"name"`
	Type    string        `json:"type"`
	Values  []string      `json:"values"`
	Min     *int64        `json:"min"`
	Max     *int64        `json:"max"`
	Buckets []bucketEntry `json:"buckets"`
}

// bucketEntry is one bucket of a bucket attribute.
type bucketEntry struct {
	Value string `json:"value"`
	From  *int64 `json:"from"`
}

// categoryEntry is one category as a catalogue gives it.
type categoryEntry struct {
	ID         string              `json:"id"`
	Parent     string              `json:"parent"`
	Attributes []categoryAttribute `json:"attributes"`
	Price      PriceNeed           `json:"price"`
	Bands      []bandEntry         `json:"bands"`
	Flags      []string            `json:"flags"`
	Legal      []string            `json:"legal"`
}

// categoryAttribute is one of a category's attributes.
type categoryAttribute struct {
	Name     string `json:"name"`
	Required bool   `json:"required"`
}

// bandEntry is one of a category's bands.
type bandEntry struct {
	Currency string `json:"currency"`
	Min      string `json:"min"`
	Max      string `json:"max"`
}

// Parse reads data, a catalogue's document, strictly, and checks it. It refuses, all at once, each at its JSON path:
//
//   - a "v" other than 1 (UnknownFormat); a "version" that isn't a whole number from 1 (NotAVersion), or that is
//     below atLeast, the edition its reader has in force (Stale);
//   - a price band that isn't an amount, as nip99.ParseAmount reads one, with no zero ending its decimals, as a label
//     writes it (BadPriceBand), and one given twice (Repeated);
//   - a name not written as its kind is (BadName): a namespace or a category's ID, 1 to 128 bytes of UTF-8 with no
//     space or control character, and a category's ID in lowercase too; an attribute's name, 1 to 64 lowercase ASCII
//     letters, digits, "_" and "-"; a value or a bucket, 1 to 128 bytes of UTF-8 with no control character; a risk
//     flag or a legal tag, 1 to 64 lowercase ASCII letters, digits, "." and "-";
//   - anything given twice where it names one thing (Repeated), and an attribute named "price", as a price's labels
//     are (Reserved);
//   - an attribute's type other than enum, int, year, bucket and flag (UnknownType), and settings its type doesn't
//     take or lacks (WrongSettings): an enum takes values, one or more; an int a min and a max, the lower first; a
//     year the same, from 1000 to 9999; a bucket buckets, one or more, their froms rising; and a flag nothing;
//   - a parent the catalogue doesn't have (UnknownParent); a cycle of parents, once, at the parent of its category
//     the catalogue gives first (Cycle); and a category more than 16 levels from the top, or in a cycle longer than
//     that (TooDeep);
//   - a category's attribute the catalogue doesn't have (UnknownAttribute), or one an ancestor gives (Repeated);
//   - a price need other than required, optional and none (BadPrice), and a band that isn't two amounts (as
//     nip99.ParseAmount reads them), the lower first, in a currency as NIP-99 writes one, for a category with a price
//     (BadBand);
//   - no categories (NoCategories).
//
// How long a document may be is its caller's to limit.
func Parse(data []byte, atLeast int) (*Catalogue, error) {
	var d document
	if err := strict.DecodeFile(data, &d); err != nil {
		return nil, err
	}
	p := parser{d: d, attributes: map[string]attribute{}, index: map[string]int{}}
	p.header(atLeast)
	p.readPriceBands()
	p.readAttributes()
	p.readCategories()
	if err := p.refusals.Err(); err != nil {
		return nil, err
	}
	return &Catalogue{version: d.Version, namespace: d.Namespace, categories: p.resolved}, nil
}

// parser checks one catalogue, and resolves its categories.
type parser struct {
	d          document
	refusals   strict.Collector
	attributes map[string]attribute // by name, those with a name as an attribute's is written
	index      map[string]int       // each category's entry, by ID, for those with an ID written as one is
	priceBands priceBands           // the floors, ascending: the document's, or the standard ones
	resolved   map[string]*resolved
}

// header checks the version and the namespace.
func (p *parser) header(atLeast int) {
	switch {
	case p.d.Version < 1:
		p.refusals.Refuse("$.version", NotAVersion)
	case p.d.Version < atLeast:
		p.refusals.Refuse("$.version", Stale)
	}
	if !isText(p.d.Namespace, false) {
		p.refusals.Refuse("$.namespace", BadName)
	}
}

// readPriceBands checks the price bands' floors, and keeps them, ascending: the standard ones when the document names
// none. Equal floors are written alike, as no floor's decimals end with a zero, so a floor's text names it.
func (p *parser) readPriceBands() {
	if p.d.PriceBands == nil {
		p.priceBands = standardPriceBands()
		return
	}
	floors := make(priceBands, 0, len(*p.d.PriceBands))
	given := make(map[string]bool, len(*p.d.PriceBands))
	for index, text := range *p.d.PriceBands {
		at := "$.priceBands[" + strconv.Itoa(index) + "]"
		floor, err := nip99.ParseAmount(text)
		switch {
		case err != nil || floor.Decimals() > 0 && strings.HasSuffix(text, "0"):
			p.refusals.Refuse(at, BadPriceBand)
		case given[text]:
			p.refusals.Refuse(at, Repeated)
		default:
			given[text] = true
			floors = append(floors, floor)
		}
	}
	slices.SortFunc(floors, nip99.Amount.Compare)
	p.priceBands = floors
}

// readAttributes checks each attribute, and keeps those with a name.
func (p *parser) readAttributes() {
	for index, entry := range p.d.Attributes {
		at := "$.attributes[" + strconv.Itoa(index) + "]"
		switch _, taken := p.attributes[entry.Name]; {
		case !isName(entry.Name, "_-"):
			p.refusals.Refuse(at+".name", BadName)
			continue
		case entry.Name == priceLabel:
			p.refusals.Refuse(at+".name", Reserved)
			continue
		case taken:
			p.refusals.Refuse(at+".name", Repeated)
			continue
		}
		// Kept even when refused, so the categories naming it aren't refused again.
		p.attributes[entry.Name], _ = p.attribute(at, entry)
	}
}

// attribute checks one attribute's type and settings.
func (p *parser) attribute(at string, entry attributeEntry) (attribute, bool) {
	noValues, noRange, noBuckets := entry.Values == nil, entry.Min == nil && entry.Max == nil, entry.Buckets == nil
	a := attribute{kind: entry.Type}
	hasRange := entry.Min != nil && entry.Max != nil && *entry.Min <= *entry.Max
	if hasRange {
		a.min, a.max = *entry.Min, *entry.Max
	}
	var settled bool
	switch entry.Type {
	case typeEnum:
		settled = len(entry.Values) > 0 && noRange && noBuckets
		a.values = p.values(entry.Values, func(index int) string {
			return at + ".values[" + strconv.Itoa(index) + "]"
		})
	case typeInt:
		settled = hasRange && noValues && noBuckets
	case typeYear:
		settled = hasRange && a.min >= 1000 && a.max <= 9999 && noValues && noBuckets
	case typeBucket:
		settled = len(entry.Buckets) > 0 && risingFroms(entry.Buckets) && noValues && noRange
		names := make([]string, len(entry.Buckets))
		for index, bucket := range entry.Buckets {
			names[index] = bucket.Value
		}
		a.values = p.values(names, func(index int) string {
			return at + ".buckets[" + strconv.Itoa(index) + "].value"
		})
	case typeFlag:
		settled = noValues && noRange && noBuckets
	default:
		p.refusals.Refuse(at+".type", UnknownType)
		return attribute{}, false
	}
	if !settled {
		p.refusals.Refuse(at, WrongSettings)
		return attribute{}, false
	}
	return a, true
}

// values checks an enum's or a bucket attribute's values, each at the path pathOf gives its index, and gives those
// that are written as a value is, each once.
func (p *parser) values(texts []string, pathOf func(int) string) []string {
	values := make([]string, 0, len(texts))
	for index, text := range texts {
		switch {
		case !isText(text, true):
			p.refusals.Refuse(pathOf(index), BadName)
		case slices.Contains(values, text):
			p.refusals.Refuse(pathOf(index), Repeated)
		default:
			values = append(values, text)
		}
	}
	return values
}

// risingFroms reports whether every bucket has a from, each above the one before.
func risingFroms(buckets []bucketEntry) bool {
	for index, bucket := range buckets {
		if bucket.From == nil || index > 0 && *bucket.From <= *buckets[index-1].From {
			return false
		}
	}
	return true
}

// isName reports whether text is 1 to 64 lowercase ASCII letters and digits, and the bytes in extra.
func isName(text, extra string) bool {
	if text == "" || len(text) > longestName {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || strings.IndexByte(extra, c) >= 0) {
			return false
		}
	}
	return true
}

// isText reports whether text is 1 to 128 bytes of UTF-8 with no control character, and, unless spaces is true, no
// space either.
func isText(text string, spaces bool) bool {
	if text == "" || len(text) > longestValue || !utf8.ValidString(text) {
		return false
	}
	for _, r := range text {
		if unicode.IsControl(r) || !spaces && unicode.IsSpace(r) || r == '\u2028' || r == '\u2029' {
			return false
		}
	}
	return true
}

// band reads a band's amounts, and reports whether they're plain decimals, the lower first.
func band(entry bandEntry) (Band, bool) {
	low, lowErr := nip99.ParseAmount(entry.Min)
	high, highErr := nip99.ParseAmount(entry.Max)
	if lowErr != nil || highErr != nil || low.Compare(high) > 0 {
		return Band{}, false
	}
	return Band{Min: low, Max: high}, true
}

// readCategories checks each category, and resolves those that read well with what they take from their ancestors.
func (p *parser) readCategories() {
	if len(p.d.Categories) == 0 {
		p.refusals.Refuse("$.categories", NoCategories)
		return
	}
	for index, entry := range p.d.Categories {
		switch _, taken := p.index[entry.ID]; {
		case !isText(entry.ID, false) || strings.ToLower(entry.ID) != entry.ID:
			p.refusals.Refuse(categoryPath(index)+".id", BadName)
		case taken:
			p.refusals.Refuse(categoryPath(index)+".id", Repeated)
		default:
			p.index[entry.ID] = index
		}
	}
	parents := map[string]bool{}
	for _, entry := range p.d.Categories {
		parents[entry.Parent] = true
	}
	p.resolved = make(map[string]*resolved, len(p.index))
	inCycle := map[int]bool{}
	for index, entry := range p.d.Categories {
		if at, indexed := p.index[entry.ID]; !indexed || at != index {
			continue // refused as its ID
		}
		own := p.checkOwn(index, entry)
		chain, ok := p.chain(index, inCycle)
		if ok && own {
			p.resolve(chain, !parents[entry.ID])
		}
	}
}

// categoryPath is the path of the category entry at index.
func categoryPath(index int) string {
	return "$.categories[" + strconv.Itoa(index) + "]"
}

// checkOwn checks what one category gives of its own: its attributes' names, its price need, its bands, its flags and
// its legal tags. It reports whether they read well.
func (p *parser) checkOwn(index int, entry categoryEntry) bool {
	at := categoryPath(index)
	ok := true
	refuse := func(path string, problem strict.Problem) {
		p.refusals.Refuse(path, problem)
		ok = false
	}
	for k, a := range entry.Attributes {
		path := at + ".attributes[" + strconv.Itoa(k) + "].name"
		given := func(b categoryAttribute) bool { return b.Name == a.Name }
		if _, known := p.attributes[a.Name]; !known {
			refuse(path, UnknownAttribute)
		} else if slices.ContainsFunc(entry.Attributes[:k], given) {
			refuse(path, Repeated)
		}
	}
	switch entry.Price {
	case "", PriceRequired, PriceOptional, PriceNone:
	default:
		refuse(at+".price", BadPrice)
	}
	for k, b := range entry.Bands {
		path := at + ".bands[" + strconv.Itoa(k) + "]"
		if _, isBand := band(b); !isBand || !nip99.ValidCurrency(b.Currency) {
			refuse(path, BadBand)
		} else if slices.ContainsFunc(entry.Bands[:k], func(c bandEntry) bool { return c.Currency == b.Currency }) {
			refuse(path+".currency", Repeated)
		}
	}
	for _, list := range []struct {
		name  string
		names []string
	}{{"flags", entry.Flags}, {"legal", entry.Legal}} {
		for k, name := range list.names {
			path := at + "." + list.name + "[" + strconv.Itoa(k) + "]"
			if !isName(name, ".-") {
				refuse(path, BadName)
			} else if slices.Contains(list.names[:k], name) {
				refuse(path, Repeated)
			}
		}
	}
	return ok
}

// chain gives the entries of the category at index and its ancestors, from the top, and reports whether they make a
// chain: each parent known, no cycle, and at most 16 levels. The first walk to meet a cycle, from a category in it or
// below it, refuses the cycle at the parent of its category the catalogue gives first, and notes its categories in
// inCycle, where every later walk stops, so each cycle is refused once. It refuses each category more than 16 levels
// down, as each category of a cycle longer than that is. A category below an unknown parent or a cycle is left out,
// and refused no more. So every category it leaves out, a refusal names.
func (p *parser) chain(index int, inCycle map[int]bool) ([]int, bool) {
	chain := []int{index}
	for at := index; p.d.Categories[at].Parent != ""; {
		parent, known := p.index[p.d.Categories[at].Parent]
		switch {
		case !known:
			if at == index {
				p.refusals.Refuse(categoryPath(index)+".parent", UnknownParent)
			}
			return nil, false
		case inCycle[parent]:
			return nil, false // in or below a cycle refused already
		}
		if loop := slices.Index(chain, parent); loop >= 0 {
			cycle := chain[loop:]
			p.refusals.Refuse(categoryPath(slices.Min(cycle))+".parent", Cycle)
			for _, member := range cycle {
				inCycle[member] = true
			}
			return nil, false
		}
		chain = append(chain, parent)
		if len(chain) > maxDepth {
			// Too deep, or in a cycle longer than the bound: refused either way, and no walk goes further.
			p.refusals.Refuse(categoryPath(index)+".parent", TooDeep)
			return nil, false
		}
		at = parent
	}
	slices.Reverse(chain)
	return chain, true
}

// resolve keeps the category whose entries chain gives, from the top, with what it takes from its ancestors. An
// attribute an ancestor gives already is refused at the category that gives it again.
func (p *parser) resolve(chain []int, isLeaf bool) {
	own := chain[len(chain)-1]
	entry := p.d.Categories[own]
	r := &resolved{attributes: map[string]attribute{}, bands: map[string]Band{}, priceBands: p.priceBands}
	r.ID, r.IsLeaf, r.Price = entry.ID, isLeaf, PriceOptional
	var bands []bandEntry
	for _, index := range chain {
		e := p.d.Categories[index]
		r.Chain = append(r.Chain, e.ID)
		for k, a := range e.Attributes {
			if _, given := r.attributes[a.Name]; given {
				if index == own {
					p.refusals.Refuse(categoryPath(own)+".attributes["+strconv.Itoa(k)+"].name", Repeated)
				}
				continue
			}
			r.attributes[a.Name] = p.attributes[a.Name]
			if a.Required {
				r.required = append(r.required, a.Name)
			}
		}
		if e.Price != "" {
			r.Price = e.Price
		}
		if len(e.Bands) > 0 {
			bands = e.Bands
		}
		r.Flags = appendNew(r.Flags, e.Flags)
		r.Legal = appendNew(r.Legal, e.Legal)
	}
	switch {
	case r.Price == PriceNone && len(entry.Bands) > 0:
		p.refusals.Refuse(categoryPath(own)+".bands", BadBand)
	case r.Price != PriceNone:
		for _, b := range bands {
			r.bands[b.Currency], _ = band(b)
		}
	}
	r.of = r
	p.resolved[r.ID] = r
}

// appendNew appends to list each of names it doesn't hold yet.
func appendNew(list, names []string) []string {
	for _, name := range names {
		if !slices.Contains(list, name) {
			list = append(list, name)
		}
	}
	return list
}
