package intake

import (
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ReporterMaterial is the kind of material intake keeps a case's reporter under in the sealed store: how to reach the
// person who made the report (Reporter), which the case's Reporter references, for the operator's answers. A report
// for an anonymous reason keeps none, and neither does a draft. The instance's schedule names it, with its class and
// how long it's kept, as it names ReportMaterial.
const ReporterMaterial = "reporter"

// Reporter is how to reach the person who made a report, as intake keeps it, sealed: the key the report came from,
// which the operator's answers are gift-wrapped to, and the contact the report gave, if any. Its JSON is
// {"key", "contact"}, each left out when empty, as ParseReporter reads it.
//
// A report for a reason the catalogue gives as anonymous keeps none: not the key it came from, which the reporter's
// device made for that report alone, and no contact, as intake refuses such a report that gives one
// (ContactOnAnonymous).
type Reporter struct {
	// Key is the key the report came from, as 64 lowercase hex digits; empty for a person who left only a contact.
	Key string `json:"key,omitempty"`
	// Contact is how the person said they may be reached, as their report gave it; empty for none.
	Contact string `json:"contact,omitempty"`
}

// ParseReporter reads a reporter's material, as intake keeps it. It refuses, as strict does, JSON that isn't one
// object of the two keys, each holding text; and with its own refusals, a key that isn't 64 lowercase hex digits
// (nostr's NotLowercaseHex) and a reporter with neither a key nor a contact (NoReporter). A refusal is a
// strict.Errors, which never repeats a value.
func ParseReporter(raw []byte) (Reporter, error) {
	var reporter Reporter
	if err := strict.Decode(raw, &reporter); err != nil {
		return Reporter{}, err
	}
	var refusals strict.Collector
	switch {
	case reporter.Key != "" && !isHex64(reporter.Key):
		refusals.Refuse("$.key", nostr.NotLowercaseHex)
	case reporter == (Reporter{}):
		refusals.Refuse("$", NoReporter)
	}
	if err := refusals.Err(); err != nil {
		return Reporter{}, err
	}
	return reporter, nil
}
