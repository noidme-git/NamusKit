package nip11

import (
	"encoding/json"
	"fmt"
	"maps"
	"slices"
)

// Document is a relay's information document (NIP-11), as a relay serves it to a client that asks for
// application/nostr+json. Each field is left out while it's empty.
type Document struct {
	// Name is the relay's name (name).
	Name string
	// Description says what the relay is for (description).
	Description string
	// Contact is how to reach its operator, such as a mailto: or https: link (contact).
	Contact string
	// SupportedNIPs are the NIPs the relay supports, each 1 or more (supported_nips). They're written ascending, once
	// each.
	SupportedNIPs []int
	// Software is a link to the relay's software (software).
	Software string
	// Version is the software's version (version).
	Version string
	// Limitation is what the relay accepts (limitation). It's left out while it sets no limit.
	Limitation Limitation
	// Extensions are the document's other fields, by name: NIP-11's that this type doesn't name, such as icon, and a
	// relay's own, such as a search relay's account of how it ranks what it serves. Each is one JSON value. A name
	// this type writes is refused, so no field is written twice.
	Extensions map[string]json.RawMessage
}

// MarshalJSON writes the document, its keys sorted, leaving out each field that's empty. It refuses with ErrDocument
// a NIP below 1, and an extension with no name, a name the document writes itself, or a value that isn't one JSON
// value; and with ErrLimitation a limitation it can't write.
func (d Document) MarshalJSON() ([]byte, error) {
	fields := map[string]any{}
	texts := []struct {
		key   string
		value string
	}{
		{"name", d.Name},
		{"description", d.Description},
		{"contact", d.Contact},
		{"software", d.Software},
		{"version", d.Version},
	}
	for _, text := range texts {
		if text.value != "" {
			fields[text.key] = text.value
		}
	}
	if len(d.SupportedNIPs) > 0 {
		nips := slices.Compact(slices.Sorted(slices.Values(d.SupportedNIPs)))
		if nips[0] < 1 {
			return nil, fmt.Errorf("%w: supported_nips: a NIP below 1", ErrDocument)
		}
		fields["supported_nips"] = nips
	}
	if d.Limitation != (Limitation{}) {
		fields["limitation"] = d.Limitation
	}
	for _, name := range slices.Sorted(maps.Keys(d.Extensions)) {
		value := d.Extensions[name]
		switch {
		case name == "":
			return nil, fmt.Errorf("%w: an extension with no name", ErrDocument)
		case isDocumentField(name):
			return nil, fmt.Errorf("%w: %s: an extension named as a field the document writes", ErrDocument, name)
		case !json.Valid(value):
			return nil, fmt.Errorf("%w: %s: an extension that isn't one JSON value", ErrDocument, name)
		}
		fields[name] = value
	}
	return json.Marshal(fields)
}

// isDocumentField reports whether name is a field Document writes itself.
func isDocumentField(name string) bool {
	return slices.Contains([]string{"name", "description", "contact", "supported_nips", "software", "version",
		"limitation"}, name)
}
