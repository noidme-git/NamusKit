package nip11_test

import (
	"encoding/json"
	"maps"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip11"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// informationInput is a relay's information document, as the kit reads it: one a relay writes, or one with values no
// relay writes, which the kit falls back from.
type informationInput struct {
	Document json.RawMessage `json:"document"`
}

// informationExpect is what the kit keeps of a document: its limits, written back in the document's fields, each
// limit it wasn't given at the kit's fallback and each it assumes none of left out; and the NIPs the relay supports.
type informationExpect struct {
	Limitation    json.RawMessage `json:"limitation"`
	SupportedNIPs []int           `json:"supported_nips"`
}

// keptLimits are the limits the kit keeps, by the field names it reads them by: each left out, nil, when the kit
// assumes none.
type keptLimits struct {
	MaxMessageLength    *int        `json:"max_message_length"`
	MaxSubscriptions    *int        `json:"max_subscriptions"`
	MaxLimit            *int        `json:"max_limit"`
	DefaultLimit        *int        `json:"default_limit"`
	MaxFilters          *int        `json:"max_filters"`
	MaxFilterValues     *int        `json:"max_filter_values"`
	MaxEventTags        *int        `json:"max_event_tags"`
	MaxContentLength    *int        `json:"max_content_length"`
	MinPowDifficulty    *int        `json:"min_pow_difficulty"`
	AuthRequired        *bool       `json:"auth_required"`
	RestrictedWrites    *bool       `json:"restricted_writes"`
	CreatedAtLowerLimit *int64      `json:"created_at_lower_limit"`
	CreatedAtUpperLimit *int64      `json:"created_at_upper_limit"`
	WriteBuckets        keptBuckets `json:"write_buckets"`
}

// keptBuckets are the write buckets the kit keeps, each nil when it assumes none.
type keptBuckets struct {
	Network *nip11.WriteBucket `json:"network"`
	Key     *nip11.WriteBucket `json:"key"`
}

// A relay writes its information document and reads none, so for each document the kit reads, the test writes back
// what the kit keeps of it: a relay that publishes those limits writes them under the field names the kit reads and
// with the values it keeps, Limitation each limit and Document each NIP, so a document a relay writes from its limits
// is read as those limits. A flag that's false and one left out are the same to a client, and so are no NIPs and none
// written. A limit the kit keeps that a Limitation can't hold fails the case as it's read. The kit has written the
// area, so a run without it fails.
func TestRelayInformationVectors(t *testing.T) {
	vectors.Require(t, "relay-information").Run(t, func(t *testing.T, c vectors.Case) {
		var input informationInput
		var expect informationExpect
		c.Decode(t, &input, &expect)
		var kept keptLimits
		if err := strict.Decode(expect.Limitation, &kept); err != nil {
			t.Fatalf("the limits the kit keeps: %v", err)
		}
		document := nip11.Document{SupportedNIPs: expect.SupportedNIPs, Limitation: limitationOf(kept)}
		written, err := json.Marshal(document)
		if err != nil {
			t.Fatalf("Marshal: %v", err)
		}
		var got struct {
			Limitation    map[string]any `json:"limitation"`
			SupportedNIPs []int          `json:"supported_nips"`
		}
		if err := json.Unmarshal(written, &got); err != nil {
			t.Fatalf("the document the relay writes: %v", err)
		}
		var want map[string]any
		if err := json.Unmarshal(expect.Limitation, &want); err != nil {
			t.Fatalf("its limitation: %v", err)
		}
		isFalse := func(_ string, value any) bool { return value == false }
		maps.DeleteFunc(got.Limitation, isFalse)
		maps.DeleteFunc(want, isFalse)
		if !reflect.DeepEqual(got.Limitation, want) {
			t.Fatalf("Limitation writes %v; the kit keeps %v", got.Limitation, want)
		}
		if !slices.Equal(got.SupportedNIPs, expect.SupportedNIPs) {
			t.Fatalf("Document writes the NIPs %v; the kit keeps %v", got.SupportedNIPs, expect.SupportedNIPs)
		}
	})
}

// limitationOf is the Limitation that holds the limits the kit keeps, each it assumes none of at zero.
func limitationOf(kept keptLimits) nip11.Limitation {
	number := func(value *int) int {
		if value == nil {
			return 0
		}
		return *value
	}
	seconds := func(value *int64) time.Duration {
		if value == nil {
			return 0
		}
		return time.Duration(*value) * time.Second
	}
	bucket := func(value *nip11.WriteBucket) nip11.WriteBucket {
		if value == nil {
			return nip11.WriteBucket{}
		}
		return *value
	}
	return nip11.Limitation{
		MaxMessageLength:    number(kept.MaxMessageLength),
		MaxSubscriptions:    number(kept.MaxSubscriptions),
		MaxLimit:            number(kept.MaxLimit),
		DefaultLimit:        number(kept.DefaultLimit),
		MaxFilters:          number(kept.MaxFilters),
		MaxFilterValues:     number(kept.MaxFilterValues),
		MaxEventTags:        number(kept.MaxEventTags),
		MaxContentLength:    number(kept.MaxContentLength),
		MinPowDifficulty:    number(kept.MinPowDifficulty),
		AuthRequired:        kept.AuthRequired != nil && *kept.AuthRequired,
		RestrictedWrites:    kept.RestrictedWrites != nil && *kept.RestrictedWrites,
		CreatedAtLowerLimit: seconds(kept.CreatedAtLowerLimit),
		CreatedAtUpperLimit: seconds(kept.CreatedAtUpperLimit),
		WritesPerNetwork:    bucket(kept.WriteBuckets.Network),
		WritesPerKey:        bucket(kept.WriteBuckets.Key),
	}
}
