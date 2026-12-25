package doc_test

import (
	"encoding/json"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/fold"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// kitNamespace is the namespace of the kit's listings' labels: NIP-32's "ugc", the kit's when an app gives none.
const kitNamespace = "ugc"

// kitEventInput is an event a marketplace's relay receives from the kit: unsigned, with its ID.
type kitEventInput struct {
	Event json.RawMessage `json:"event"`
}

// kitEventExpect is what the kit reads an event as: a listing, the addresses a deletion takes down, or a refusal.
type kitEventExpect struct {
	Listing *kitDocListing `json:"listing"`
	Deletes []string       `json:"deletes"`
	Refused bool           `json:"refused"`
}

// kitDocListing is a listing as the kit reads it, of which a document holds where and how it's found and until when:
// relay/nip99's test reads its title and photos, and relay/policy/listing's its category.
type kitDocListing struct {
	Address    string          `json:"address"`
	Category   json.RawMessage `json:"category"`
	State      string          `json:"state"`
	Title      json.RawMessage `json:"title"`
	Price      *kitDocPrice    `json:"price"`
	Photos     json.RawMessage `json:"photos"`
	Cells      []string        `json:"cells"`
	Topics     []string        `json:"topics"`
	Expiration *int64          `json:"expiration"`
}

// kitDocPrice is a listing's price as the kit reads it, of which a document holds NIP-99's amount, currency and
// frequency.
type kitDocPrice struct {
	Amount     string          `json:"amount"`
	UpTo       json.RawMessage `json:"upTo"`
	Currency   string          `json:"currency"`
	Period     string          `json:"period"`
	Negotiable json.RawMessage `json:"negotiable"`
}

// foldKeys keys a text's words as a search relay does: relay/fold's tokens' keys.
func foldKeys(text string) []string {
	var keys []string
	for _, token := range fold.Tokens(text) {
		keys = append(keys, token.Key)
	}
	return keys
}

// A search relay for listings, which hides sold ones until a query asks for them, makes a document of every listing
// the kit sends: at its address, filed in its cells and under its topics, at its price, until its expiry, hidden when
// the kit reads it as closed, and found by the words of its title. It makes none of a deletion, which its index reads
// to take down the addresses it names. The events the kit refuses to read never reach an index: the write policy
// refuses them (relay/policy/listing's test). The kit has written the area, so a run without it fails.
func TestListingEventsVectors(t *testing.T) {
	builder, err := doc.NewBuilder(listingsSpec(), kitNamespace, foldKeys)
	if err != nil {
		t.Fatalf("NewBuilder: %v", err)
	}
	vectors.Require(t, "listing-events").Run(t, func(t *testing.T, c vectors.Case) {
		var input kitEventInput
		var expect kitEventExpect
		c.Decode(t, &input, &expect)
		event, err := nostr.ParseRumor(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read as an unsigned event with its own ID: %v", err)
		}
		switch {
		case expect.Listing != nil && expect.Deletes == nil && !expect.Refused:
			checkKitDoc(t, builder, event, *expect.Listing)
		case expect.Listing == nil && expect.Deletes != nil && !expect.Refused:
			_, err := builder.Doc(event)
			if skip, isSkip := errors.AsType[doc.Skip](err); !isSkip || skip.Reason != doc.OtherKind {
				t.Fatalf("Doc(a deletion) = %v; want it skipped as %q", err, doc.OtherKind)
			}
		case expect.Listing == nil && expect.Deletes == nil && expect.Refused:
			// The write policy refuses it before any index sees it: relay/policy/listing's test checks it.
		default:
			t.Fatal("its expect gives none or more than one of a listing, a deletion's addresses and a refusal")
		}
	})
}

// checkKitDoc checks that the document builder makes of event holds the listing as the kit reads it.
func checkKitDoc(t *testing.T, builder doc.Builder, event nostr.Event, want kitDocListing) {
	t.Helper()
	d, err := builder.Doc(event)
	if err != nil {
		t.Fatalf("Doc: %v", err)
	}
	if got := d.Address.String(); got != want.Address {
		t.Errorf("Address = %q, want %q", got, want.Address)
	}
	if !slices.Equal(d.Cells, want.Cells) {
		t.Errorf("Cells = %q, want %q", d.Cells, want.Cells)
	}
	if got := slices.Sorted(slices.Values(d.Topics)); !slices.Equal(got, want.Topics) {
		t.Errorf("Topics = %q, want %q", got, want.Topics)
	}
	switch {
	case want.Price == nil && !d.Price.IsZero():
		t.Errorf("Price = %+v, want none", d.Price)
	case want.Price != nil && (d.Price.Amount.String() != want.Price.Amount || d.Price.Currency != want.Price.Currency ||
		d.Price.Frequency != want.Price.Period):
		t.Errorf("Price = %s %s %q, want %s %s %q", d.Price.Amount, d.Price.Currency, d.Price.Frequency,
			want.Price.Amount, want.Price.Currency, want.Price.Period)
	}
	var expires time.Time
	if want.Expiration != nil {
		expires = time.Unix(*want.Expiration, 0).UTC()
	}
	if !d.Expires.Equal(expires) {
		t.Errorf("Expires = %v, want %v", d.Expires, expires)
	}
	switch want.State {
	case "live":
		if d.Hidden {
			t.Errorf("a live listing is hidden, with the status %q", d.Status)
		}
	case "closed":
		if !d.Hidden {
			t.Errorf("a closed listing isn't hidden, with the status %q", d.Status)
		}
	default:
		t.Errorf("state %q isn't one the area gives", want.State)
	}
	if len(d.Words[doc.Title]) == 0 {
		t.Error("the document holds no word of its title")
	}
}
