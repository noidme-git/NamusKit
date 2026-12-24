package nostr

import (
	"reflect"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Filter is what a request asks a relay for (NIP-01), with NIP-50's search. A list left nil isn't a condition. An
// empty list is one no event meets, as NIP-01 says: it never stands for a list left out. It reads and writes its JSON
// itself, whichever decoder or encoder asks: UnmarshalJSON reads it as ParseFilter does, and MarshalJSON writes it as
// a client sends it.
type Filter struct {
	// IDs are the IDs of the events the filter takes, as 64 lowercase hex digits.
	IDs []string
	// Authors are the public keys whose events the filter takes, as 64 lowercase hex digits.
	Authors []string
	// Kinds are the kinds the filter takes.
	Kinds []Kind
	// Tags are the filter's tag conditions, by the tag's name, one letter from a to z or A to Z: "#e" gives Tags["e"].
	// An event meets one when one of its tags of that name has one of the values as its first value, the one relays
	// index. The values of "e" and "p" are event IDs and public keys, as 64 lowercase hex digits. A name with no
	// values is a condition no event meets.
	Tags map[string][]string
	// Since is the earliest date an event may give, in seconds since 1970 began.
	Since *int64
	// Until is the latest date an event may give.
	Until *int64
	// Limit is how many stored events the request asks for at most. It isn't a condition an event meets.
	Limit *int64
	// Search is NIP-50's query, whose meaning is a search relay's. It isn't a condition Matches checks.
	Search *string
}

// tagLetters are the letters of the tag keys a filter may give: "#" and one of them (NIP-01).
const tagLetters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"

// hexTags are the tags whose values a filter gives as 64 lowercase hex digits: event IDs and public keys (NIP-01).
const hexTags = "ep"

// ParseFilter reads raw, one JSON object, as a filter, strictly: only the keys NIP-01 and NIP-50 name (ids, authors,
// kinds, a tag's "#" and one letter, since, until, limit and search), each exactly as it's written and none twice at
// any depth; ids, authors and the values of #e and #p as 64 lowercase hex digits; kinds from 0 to 65,535; since,
// until and limit from 0 to 2^53 − 1, as integers; and every other value of its key's JSON type. A key given as null
// is read as left out. A refusal is a strict.Errors: strict's own, for a document it refuses, or else the values this
// package refuses, at once, within the bounds a strict.Collector keeps.
//
// It sets no limit on how many values a list holds: that limit is a relay's to publish, and its read budget checks it.
func ParseFilter(raw []byte) (Filter, error) {
	read := reflect.New(filterShape())
	if err := strict.Decode(raw, read.Interface()); err != nil {
		return Filter{}, err
	}
	fields := read.Elem()
	var filter Filter
	var refusals strict.Collector
	refuseUnlessHex := func(path string, values []string) {
		for index, value := range values {
			if refusals.IsFull() {
				return
			}
			if !isLowercaseHex(value, 64) {
				refusals.Refuse(path+"["+strconv.Itoa(index)+"]", NotLowercaseHex)
			}
		}
	}
	filter.IDs = given[[]string](fields, "IDs")
	refuseUnlessHex("$.ids", filter.IDs)
	filter.Authors = given[[]string](fields, "Authors")
	refuseUnlessHex("$.authors", filter.Authors)
	filter.Kinds = given[[]Kind](fields, "Kinds")
	for index, kind := range filter.Kinds {
		if refusals.IsFull() {
			break
		}
		if !kind.isValid() {
			refusals.Refuse("$.kinds["+strconv.Itoa(index)+"]", OutOfRange)
		}
	}
	for _, letter := range tagLetters {
		values := given[[]string](fields, tagField(letter))
		if values == nil {
			continue
		}
		if filter.Tags == nil {
			filter.Tags = map[string][]string{}
		}
		filter.Tags[string(letter)] = values
		if strings.ContainsRune(hexTags, letter) {
			refuseUnlessHex(`$["#`+string(letter)+`"]`, values)
		}
	}
	filter.Since = given[*int64](fields, "Since")
	if filter.Since != nil && !isDate(*filter.Since) {
		refusals.Refuse("$.since", OutOfRange)
	}
	filter.Until = given[*int64](fields, "Until")
	if filter.Until != nil && !isDate(*filter.Until) {
		refusals.Refuse("$.until", OutOfRange)
	}
	filter.Limit = given[*int64](fields, "Limit")
	if filter.Limit != nil && (*filter.Limit < 0 || *filter.Limit > largestExactInteger) {
		refusals.Refuse("$.limit", OutOfRange)
	}
	filter.Search = given[*string](fields, "Search")
	if err := refusals.Err(); err != nil {
		return Filter{}, err
	}
	return filter, nil
}

// UnmarshalJSON reads raw as ParseFilter does, so that no decoder drops a tag condition or takes a filter ParseFilter
// refuses: encoding/json returns ParseFilter's strict.Errors as they are, and strict gives each at its path under the
// filter's, as in $.filters[1].kinds[0].
func (f *Filter) UnmarshalJSON(raw []byte) error {
	filter, err := ParseFilter(raw)
	if err != nil {
		return err
	}
	*f = filter
	return nil
}

// MarshalJSON writes the filter as NIP-01 gives it, as a client sends it in a REQ: one object, with no space, of the
// keys the filter sets, in ParseFilter's order (ids, authors, kinds, the tags' "#" keys by letter, a to z then A to Z,
// since, until, limit, search), its strings written as Serialized writes them. A list left nil is left out, and an
// empty one is written as one, as no event meets it; a tag name with no values, nil or empty, is written as an empty
// list, which no event meets either. It refuses, with ParseFilter's strict.Errors, a filter that ParseFilter wouldn't
// read back as the same conditions, such as a tag name that isn't one letter, or a kind out of range, so a client
// never sends a request its relay can't read.
func (f Filter) MarshalJSON() ([]byte, error) {
	written := []byte{'{'}
	key := func(name string) {
		if len(written) > 1 {
			written = append(written, ',')
		}
		written = append(appendText(written, name), ':')
	}
	texts := func(name string, values []string) {
		key(name)
		written = append(written, '[')
		for index, value := range values {
			if index > 0 {
				written = append(written, ',')
			}
			written = appendText(written, value)
		}
		written = append(written, ']')
	}
	number := func(name string, value *int64) {
		if value != nil {
			key(name)
			written = strconv.AppendInt(written, *value, 10)
		}
	}
	if f.IDs != nil {
		texts("ids", f.IDs)
	}
	if f.Authors != nil {
		texts("authors", f.Authors)
	}
	if f.Kinds != nil {
		key("kinds")
		written = append(written, '[')
		for index, kind := range f.Kinds {
			if index > 0 {
				written = append(written, ',')
			}
			written = strconv.AppendInt(written, int64(kind), 10)
		}
		written = append(written, ']')
	}
	for _, letter := range tagLetters {
		if values, has := f.Tags[string(letter)]; has {
			texts("#"+string(letter), values)
		}
	}
	for name := range f.Tags {
		if len(name) != 1 || !strings.Contains(tagLetters, name) {
			// No key holds this name, so a relay would refuse the request: ParseFilter says why.
			texts("#"+name, f.Tags[name])
		}
	}
	number("since", f.Since)
	number("until", f.Until)
	number("limit", f.Limit)
	if f.Search != nil {
		key("search")
		written = appendText(written, *f.Search)
	}
	written = append(written, '}')
	if _, err := ParseFilter(written); err != nil {
		return nil, err
	}
	return written, nil
}

// Matches reports whether event meets every condition the filter gives (NIP-01): its ID, author and kind are among
// the filter's, its date is from Since to Until, and for each tag condition, one of its tags of that name has one of
// the values as its first value, as TagValues reads tags. Neither Limit nor Search is a condition: a caller that
// serves search checks it too. Matches reads the event as it is, and doesn't verify it.
func (f Filter) Matches(event Event) bool {
	if f.IDs != nil && !slices.Contains(f.IDs, event.ID) ||
		f.Authors != nil && !slices.Contains(f.Authors, event.PubKey) ||
		f.Kinds != nil && !slices.Contains(f.Kinds, event.Kind) ||
		f.Since != nil && event.CreatedAt < *f.Since ||
		f.Until != nil && event.CreatedAt > *f.Until {
		return false
	}
	for name, values := range f.Tags {
		if !hasTagValue(event, name, values) {
			return false
		}
	}
	return true
}

// hasTagValue reports whether one of the event's tags named name has one of values as its value, as TagValues reads
// tags.
func hasTagValue(event Event, name string, values []string) bool {
	for tag := range event.tagsNamed(name) {
		if slices.Contains(values, tag[1]) {
			return true
		}
	}
	return false
}

// filterShape is the type strict reads a filter into: a field for each key NIP-01 and NIP-50 name and for each tag
// letter, so strict refuses any other key, and a key in another case, as it does an event's. Each field stays nil
// when the filter leaves its key out: a list, or a pointer to a number or text. reflect keeps one type for one list
// of fields, so each filter reads into the same type.
func filterShape() reflect.Type {
	fields := []reflect.StructField{
		{Name: "IDs", Type: reflect.TypeFor[[]string](), Tag: `json:"ids"`},
		{Name: "Authors", Type: reflect.TypeFor[[]string](), Tag: `json:"authors"`},
		{Name: "Kinds", Type: reflect.TypeFor[[]Kind](), Tag: `json:"kinds"`},
		{Name: "Since", Type: reflect.TypeFor[*int64](), Tag: `json:"since"`},
		{Name: "Until", Type: reflect.TypeFor[*int64](), Tag: `json:"until"`},
		{Name: "Limit", Type: reflect.TypeFor[*int64](), Tag: `json:"limit"`},
		{Name: "Search", Type: reflect.TypeFor[*string](), Tag: `json:"search"`},
	}
	for _, letter := range tagLetters {
		fields = append(fields, reflect.StructField{
			Name: tagField(letter),
			Type: reflect.TypeFor[[]string](),
			Tag:  reflect.StructTag(`json:"#` + string(letter) + `"`),
		})
	}
	return reflect.StructOf(fields)
}

// tagField is the name of the field filterShape gives a tag letter.
func tagField(letter rune) string {
	return "Tag_" + string(letter)
}

// given is what the field name of a filter filterShape read holds.
func given[T any](fields reflect.Value, name string) T {
	return fields.FieldByName(name).Interface().(T)
}
