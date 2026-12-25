package content

import (
	"encoding/json"
	"io"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// contentField names the field of an event's content.
const contentField = "content"

// reading is what the rule reads of the events of a kind, as an entry of its fields gives it (KindFields), each name
// one a reason can give as its field.
type reading struct {
	content        bool
	tags, metadata []string
	join           bool
}

// fields are the fields of event the reading reads, in the order KindFields gives them, and whether it could read
// them: not when it reads metadata from content that isn't one whole JSON object (metadataFields), when it gives none.
func (r *reading) fields(event nostr.Event) ([]detect.Field, bool) {
	var fields []detect.Field
	if r.content {
		fields = append(fields, detect.Field{Name: contentField, Text: event.Content})
	}
	for _, name := range r.tags {
		for _, tag := range event.Tags {
			if len(tag) > 1 && tag[0] == name {
				fields = append(fields, detect.Field{Name: name, Text: tag[1]})
			}
		}
	}
	if len(r.metadata) > 0 {
		metadata, isWhole := metadataFields(event.Content, r.metadata)
		if !isWhole {
			return nil, false
		}
		fields = append(fields, metadata...)
	}
	return fields, true
}

// metadataFields are the text values document, a JSON object, gives each of keys, as fields named by their keys: the
// keys in the order keys lists them, and each key's values in the order the object gives them. Whatever one reader of
// the object takes for a key, the key gives: each time the object gives it, as one reader takes the first and another
// the last, and in any case (strings.EqualFold), as one reader matches keys exactly and another folds their case, as
// Go's encoding/json does. A value that isn't text gives none, nor does what's nested in one.
//
// It reports whether document is one whole JSON object, with nothing before or after it but JSON's white space, and
// gives no fields when it isn't: what this reader can't read whole, another may read otherwise, as one skips a byte
// order mark and another reads characters between NULs as UTF-16, and find names in it that no field gave.
func metadataFields(document string, keys []string) ([]detect.Field, bool) {
	given := map[string][]string{}
	values := json.NewDecoder(strings.NewReader(document))
	if start, err := values.Token(); err != nil || start != json.Delim('{') {
		return nil, false
	}
	for values.More() {
		key, err := values.Token()
		if err != nil {
			return nil, false
		}
		var value json.RawMessage
		if err := values.Decode(&value); err != nil {
			return nil, false
		}
		name, _ := key.(string) // an object's keys are text
		read := slices.IndexFunc(keys, func(each string) bool { return strings.EqualFold(each, name) })
		if read < 0 {
			continue
		}
		var text *string // nil for a null, which is no text
		if json.Unmarshal(value, &text) == nil && text != nil {
			given[keys[read]] = append(given[keys[read]], *text)
		}
	}
	if end, err := values.Token(); err != nil || end != json.Delim('}') {
		return nil, false
	}
	if _, err := values.Token(); err != io.EOF {
		return nil, false // a second value, or what isn't JSON, after the object
	}
	var fields []detect.Field
	for _, key := range keys {
		for _, text := range given[key] {
			fields = append(fields, detect.Field{Name: key, Text: text})
		}
	}
	return fields, true
}
