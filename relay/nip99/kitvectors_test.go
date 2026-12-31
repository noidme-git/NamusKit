package nip99_test

import (
	"encoding/json"
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// listingEventInput is an event a marketplace's relay receives from the kit: unsigned, with its ID.
type listingEventInput struct {
	Event json.RawMessage `json:"event"`
}

// listingEventExpect is what the kit reads an event as: a listing, the addresses a deletion takes down, or a refusal.
type listingEventExpect struct {
	Listing *kitListing `json:"listing"`
	Deletes []string    `json:"deletes"`
	Refused bool        `json:"refused"`
}

// kitListing is a listing as the kit reads it. Read gives no category, state or expiry: the catalogue says which leaf
// the topics name (relay/policy/listing's test), and a search document holds the state and the expiry
// (relay/search/doc's test).
type kitListing struct {
	Address    string          `json:"address"`
	Category   json.RawMessage `json:"category"`
	State      json.RawMessage `json:"state"`
	Title      string          `json:"title"`
	Price      *kitPrice       `json:"price"`
	Photos     []string        `json:"photos"`
	Cells      []string        `json:"cells"`
	Topics     []string        `json:"topics"`
	Expiration json.RawMessage `json:"expiration"`
}

// kitPrice is a listing's price as the kit reads it. Read gives NIP-99's amount, currency and frequency, and the
// upper amount the kits write as price_max; it reads no word on offers, which no relay part reads.
type kitPrice struct {
	Amount     string          `json:"amount"`
	UpTo       string          `json:"upTo"`
	Currency   string          `json:"currency"`
	Period     string          `json:"period"`
	Negotiable json.RawMessage `json:"negotiable"`
}

// Read reads every listing the kit sends as the kit reads it: its address, title, price, cells, topics and photos,
// with no field it finds malformed; and a deletion the kit sends as no listing, an event of a kind with no address.
// The events the kit refuses to read are the relay's write policy's to refuse, by the operator's choices of kinds,
// tags, cells and catalogue, which Read leaves to it (relay/policy/listing's test). The kit has written the area, so
// a run without it fails.
func TestListingEventsVectors(t *testing.T) {
	vectors.Require(t, "listing-events").Run(t, func(t *testing.T, c vectors.Case) {
		var input listingEventInput
		var expect listingEventExpect
		c.Decode(t, &input, &expect)
		event, err := nostr.ParseRumor(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read as an unsigned event with its own ID: %v", err)
		}
		switch {
		case expect.Listing != nil && expect.Deletes == nil && !expect.Refused:
			checkKitListing(t, event, *expect.Listing)
		case expect.Listing == nil && expect.Deletes != nil && !expect.Refused:
			_, err := nip99.Read(event)
			if problem, found := faultOf(err, "kind"); !found || problem != nip99.NotAddressable {
				t.Fatalf("Read(a deletion) = %v; want its kind %q", err, nip99.NotAddressable)
			}
		case expect.Listing == nil && expect.Deletes == nil && expect.Refused:
			// The write policy refuses it, by the operator's choices: relay/policy/listing's test checks it.
		default:
			t.Fatal("its expect gives none or more than one of a listing, a deletion's addresses and a refusal")
		}
	})
}

// checkKitListing checks that Read reads event as the kit reads it.
func checkKitListing(t *testing.T, event nostr.Event, want kitListing) {
	t.Helper()
	l, err := nip99.Read(event)
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	if got := l.Address.String(); got != want.Address {
		t.Errorf("Address = %q, want %q", got, want.Address)
	}
	if l.Title != want.Title {
		t.Errorf("Title = %q, want %q", l.Title, want.Title)
	}
	switch {
	case want.Price == nil && !l.Price.IsZero():
		t.Errorf("Price = %+v, want none", l.Price)
	case want.Price != nil && (l.Price.Amount.String() != want.Price.Amount || l.Price.Currency != want.Price.Currency ||
		l.Price.Frequency != want.Price.Period || l.Price.UpTo.String() != want.Price.UpTo):
		t.Errorf("Price = %s up to %q %s %q, want %s up to %q %s %q", l.Price.Amount, l.Price.UpTo, l.Price.Currency,
			l.Price.Frequency, want.Price.Amount, want.Price.UpTo, want.Price.Currency, want.Price.Period)
	}
	// The kit files a listing in its chain coarsest first, and writes its g tags in that order.
	if !slices.Equal(l.Cells, want.Cells) {
		t.Errorf("Cells = %q, want %q", l.Cells, want.Cells)
	}
	// The kit gives its topics sorted.
	if got := slices.Sorted(slices.Values(l.Topics)); !slices.Equal(got, want.Topics) {
		t.Errorf("Topics = %q, want %q", got, want.Topics)
	}
	// A photo an image and an imeta both give is one photo to the kit.
	var photos []string
	for _, image := range l.Images {
		if !slices.Contains(photos, image.URL) {
			photos = append(photos, image.URL)
		}
	}
	if !slices.Equal(photos, want.Photos) {
		t.Errorf("the photos are %q, want %q", photos, want.Photos)
	}
}

// faultOf is the problem Read's error gives field, and whether it gives one.
func faultOf(err error, field string) (nip99.Problem, bool) {
	faults, isFaults := errors.AsType[nip99.Errors](err)
	if !isFaults {
		return "", false
	}
	return faults.Of(field)
}
