package nostr

import (
	"reflect"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Filter is what a request asks a relay for (NIP-01), with NIP-50's search. A list left nil isn't a condition. An
// empty list is one no event meets, as NIP-01 says: it never stands for a list left out. It reads its JSON itself, as
// ParseFilter does, whichever decoder asks (UnmarshalJSON). It has no writer of its own: json.Marshal writes its Go
// field names, which aren't NIP-01's keys.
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
