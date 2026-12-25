package content

import (
	"encoding/json"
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

// fields are the fields of event the reading reads, in the order KindFields gives them.
func (r *reading) fields(event nostr.Event) []detect.Field {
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
		fields = append(fields, metadataFields(event.Content, r.metadata)...)
	}
	return fields
}

// metadataFields are the text values document, a JSON object, gives each of keys, as fields named by their keys: the
// keys in the order keys lists them, and each key's values in the order the object gives them. Whatever one reader of
// the object takes for a key, the key gives: each time the object gives it, as one reader takes the first and another
// the last, and in any case (strings.EqualFold), as one reader matches keys exactly and another folds their case, as
// Go's encoding/json does. A value that isn't text gives none, nor does what's nested in one. A document that isn't a
// JSON object gives what it gives before it stops being one.
func metadataFields(document string, keys []string) []detect.Field {
	given := map[string][]string{}
	values := json.NewDecoder(strings.NewReader(document))
	if start, err := values.Token(); err != nil || start != json.Delim('{') {
		return nil
	}
	for values.More() {
		key, err := values.Token()
		if err != nil {
			break
		}
		var value json.RawMessage
		if err := values.Decode(&value); err != nil {
			break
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
	var fields []detect.Field
	for _, key := range keys {
		for _, text := range given[key] {
			fields = append(fields, detect.Field{Name: key, Text: text})
		}
	}
	return fields
}
