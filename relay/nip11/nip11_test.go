package nip11_test

import (
	"encoding/json"
	"errors"
	"math"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip11"
)

// everyLimit sets every limit a limitation publishes, each to a value no client takes for a fallback.
var everyLimit = nip11.Limitation{
	MaxMessageLength:    131_072,
	MaxSubscriptions:    40,
	MaxLimit:            1_000,
	DefaultLimit:        100,
	MaxFilters:          30,
	MaxFilterValues:     64,
	MaxEventTags:        100,
	MaxContentLength:    32_768,
	MinPowDifficulty:    8,
	AuthRequired:        true,
	RestrictedWrites:    true,
	CreatedAtLowerLimit: 7 * 24 * time.Hour,
	CreatedAtUpperLimit: 10 * time.Minute,
	WritesPerNetwork:    nip11.WriteBucket{Burst: 60, RefillPerSecond: 3},
	WritesPerKey:        nip11.WriteBucket{Burst: 20, RefillPerSecond: 0.2},
}

// everyLimitJSON is everyLimit as NamusKitNostr's RelayLimits writes the same values, its keys sorted: the field
// names and values a client reads.
const everyLimitJSON = `{"auth_required":true,"created_at_lower_limit":604800,"created_at_upper_limit":600,` +
	`"default_limit":100,"max_content_length":32768,"max_event_tags":100,"max_filter_values":64,"max_filters":30,` +
	`"max_limit":1000,` +
	`"max_message_length":131072,"max_subscriptions":40,"min_pow_difficulty":8,"restricted_writes":true,` +
	`"write_buckets":{"key":{"burst":20,"refill_per_second":0.2},"network":{"burst":60,"refill_per_second":3}}}`

// A limitation writes each limit it's given under NIP-11's name, or the extension's a client reads, and leaves out
// each it isn't: a number at zero, a flag that's false and a bucket with neither a burst nor a refill. It never
// writes a value for one left out, so a client falls back to its own, and its keys are sorted, so the same values
// write the same bytes.
func TestLimitationJSON(t *testing.T) {
	tests := []struct {
		name       string
		limitation nip11.Limitation
		want       string
	}{
		{"every limit", everyLimit, everyLimitJSON},
		{"none", nip11.Limitation{}, `{}`},
		{"the four a common relay gives", nip11.Limitation{MaxMessageLength: 131_072, MaxSubscriptions: 20,
			MaxLimit: 500}, `{"max_limit":500,"max_message_length":131072,"max_subscriptions":20}`},
		{"one bucket", nip11.Limitation{WritesPerKey: nip11.WriteBucket{Burst: 20, RefillPerSecond: 0.2}},
			`{"write_buckets":{"key":{"burst":20,"refill_per_second":0.2}}}`},
		{"only how far ahead", nip11.Limitation{CreatedAtUpperLimit: 15 * time.Minute},
			`{"created_at_upper_limit":900}`},
		{"values per filter", nip11.Limitation{MaxFilterValues: 64, MaxFilters: 50},
			`{"max_filter_values":64,"max_filters":50}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := json.Marshal(test.limitation)
			if err != nil {
				t.Fatalf("Marshal: %v", err)
			}
			if string(got) != test.want {
				t.Errorf("Marshal =\n%s\nwant\n%s", got, test.want)
			}
		})
	}
}

// A document writes the fields it's given, its limitation and its extensions, with sorted keys, and leaves out each
// it isn't given: an empty text, no NIPs, a limitation with no limit set. Its NIPs are written ascending, once each.
func TestDocumentJSON(t *testing.T) {
	tests := []struct {
		name     string
		document nip11.Document
		want     string
	}{
		{"nothing", nip11.Document{}, `{}`},
		{"a mailbox relay",
			nip11.Document{
				Name:          "A sample relay",
				Description:   "Holds sealed messages for a week.",
				Contact:       "ops@example.org",
				SupportedNIPs: []int{59, 1, 42, 11, 1},
				Software:      "https://example.org/relay",
				Version:       "1.2.3",
				Limitation: nip11.Limitation{MaxFilters: 10, MaxFilterValues: 64, MaxLimit: 500,
					AuthRequired: true},
			},
			`{"contact":"ops@example.org","description":"Holds sealed messages for a week.",` +
				`"limitation":{"auth_required":true,"max_filter_values":64,"max_filters":10,"max_limit":500},` +
				`"name":"A sample relay","software":"https://example.org/relay","supported_nips":[1,11,42,59],` +
				`"version":"1.2.3"}`},
		{"a search relay's own field",
			nip11.Document{
				Name:          "Search",
				SupportedNIPs: []int{1, 11, 45, 50},
				Extensions: map[string]json.RawMessage{
					"ranking": json.RawMessage(`{"fields": {"title": 3, "summary": 2}}`),
					"icon":    json.RawMessage(`"https://example.org/icon.png"`),
				},
			},
			`{"icon":"https://example.org/icon.png","name":"Search",` +
				`"ranking":{"fields":{"title":3,"summary":2}},"supported_nips":[1,11,45,50]}`},
		{"a limitation with no limit set", nip11.Document{Name: "Quiet", Limitation: nip11.Limitation{}},
			`{"name":"Quiet"}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := json.Marshal(test.document)
			if err != nil {
				t.Fatalf("Marshal: %v", err)
			}
			if string(got) != test.want {
				t.Errorf("Marshal =\n%s\nwant\n%s", got, test.want)
			}
		})
	}
}

// A limitation refuses, rather than writes, a value that can't be a limit: a number below zero, an age below zero or
// not in whole seconds, and a bucket with a burst but no refill, a refill but no burst, or a refill that isn't a
// number. A document refuses a NIP below 1, an extension given a name the document writes itself, an extension with
// no name, and one that isn't JSON. Each refusal is the package's error, through Marshal's.
func TestRefusals(t *testing.T) {
	tests := []struct {
		name  string
		value any
		want  error
	}{
		{"a number below zero", nip11.Limitation{MaxLimit: -1}, nip11.ErrLimitation},
		{"a message length below zero", nip11.Limitation{MaxMessageLength: -1}, nip11.ErrLimitation},
		{"a default limit below zero", nip11.Limitation{DefaultLimit: -1}, nip11.ErrLimitation},
		{"an age below zero", nip11.Limitation{CreatedAtLowerLimit: -time.Hour}, nip11.ErrLimitation},
		{"an age in part of a second", nip11.Limitation{CreatedAtUpperLimit: 1500 * time.Millisecond},
			nip11.ErrLimitation},
		{"an age under a second", nip11.Limitation{CreatedAtUpperLimit: time.Millisecond}, nip11.ErrLimitation},
		{"a burst with no refill", nip11.Limitation{WritesPerNetwork: nip11.WriteBucket{Burst: 60}},
			nip11.ErrLimitation},
		{"a refill with no burst", nip11.Limitation{WritesPerKey: nip11.WriteBucket{RefillPerSecond: 1}},
			nip11.ErrLimitation},
		{"a burst below zero", nip11.Limitation{WritesPerKey: nip11.WriteBucket{Burst: -1, RefillPerSecond: 1}},
			nip11.ErrLimitation},
		{"a refill below zero", nip11.Limitation{WritesPerKey: nip11.WriteBucket{Burst: 1, RefillPerSecond: -1}},
			nip11.ErrLimitation},
		{"a refill that isn't a number",
			nip11.Limitation{WritesPerKey: nip11.WriteBucket{Burst: 1, RefillPerSecond: math.NaN()}},
			nip11.ErrLimitation},
		{"an endless refill",
			nip11.Limitation{WritesPerKey: nip11.WriteBucket{Burst: 1, RefillPerSecond: math.Inf(1)}},
			nip11.ErrLimitation},
		{"a NIP below 1", nip11.Document{SupportedNIPs: []int{1, 0}}, nip11.ErrDocument},
		{"an extension named as a field", nip11.Document{Extensions: map[string]json.RawMessage{
			"limitation": json.RawMessage(`{}`)}}, nip11.ErrDocument},
		{"an extension with no name", nip11.Document{Extensions: map[string]json.RawMessage{
			"": json.RawMessage(`1`)}}, nip11.ErrDocument},
		{"an extension that isn't JSON", nip11.Document{Extensions: map[string]json.RawMessage{
			"ranking": json.RawMessage(`{"fields":`)}}, nip11.ErrDocument},
		{"an empty extension", nip11.Document{Extensions: map[string]json.RawMessage{
			"ranking": nil}}, nip11.ErrDocument},
		{"a limitation it can't write", nip11.Document{Limitation: nip11.Limitation{MaxFilters: -1}},
			nip11.ErrLimitation},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := json.Marshal(test.value)
			if !errors.Is(err, test.want) {
				t.Errorf("Marshal = %s, %v; want %v", got, err, test.want)
			}
		})
	}
}
