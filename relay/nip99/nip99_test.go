package nip99_test

import (
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// seller is the made-up key of every listing here: Read checks no signature.
var seller = strings.Repeat("ab", 32)

// photoHash is a made-up photo's SHA-256, in lowercase hex.
const photoHash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"

// photo is a made-up photo's address on a made-up blob server.
const photo = "https://blobs.example.org/" + photoHash

// listing is a classified listing with every field this package reads, written as phones write one, with tags
// replaced or added by extra.
func listing(extra ...[]string) nostr.Event {
	tags := [][]string{
		{"d", "bike-42"},
		{"title", "A blue bicycle"},
		{"summary", "Barely ridden"},
		{"published_at", "1767225600"},
		{"location", "Riverside"},
		{"price", "1500.50", "XYZ"},
		{"price_max", "1800"},
		{"status", "active"},
		{"t", "sport"},
		{"t", "bicycles"},
		{"g", "tdr"},
		{"g", "tdr1"},
		{"L", "listing"},
		{"l", "negotiable", "listing"},
		{"image", photo, "800x600"},
		{"imeta", "url " + photo, "m image/jpeg", "alt A blue bicycle"},
		{"spec", "frame", "56"},
		{"spec", "colours", "blue"},
		{"spec", "colours", "red"},
	}
	for _, tag := range extra {
		if index := slices.IndexFunc(tags, func(t []string) bool { return t[0] == tag[0] }); index >= 0 &&
			!slices.Contains([]string{"t", "g", "L", "l", "image", "imeta", "spec"}, tag[0]) {
			tags[index] = tag
			continue
		}
		tags = append(tags, tag)
	}
	return nostr.Event{PubKey: seller, CreatedAt: 1767312000, Kind: 30402, Tags: tags, Content: "Details."}
}

// added is listing with tag added after its own, even one of a name it has.
func added(tag []string) nostr.Event {
	event := listing()
	event.Tags = append(event.Tags, tag)
	return event
}

// read reads event through Read, as every unit test here does, once the seeds of FuzzRead hold its JSON.
func read(t *testing.T, event nostr.Event) (nip99.Listing, error) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzRead", nostrtest.JSON(event))
	return nip99.Read(event)
}

func TestReadGivesEveryField(t *testing.T) {
	got, err := read(t, listing())
	if err != nil {
		t.Fatalf("got %v, want no error", err)
	}
	want := nip99.Listing{
		Address:     nostr.Address{Kind: 30402, PubKey: seller, Identifier: "bike-42"},
		Title:       "A blue bicycle",
		Summary:     "Barely ridden",
		Description: "Details.",
		Published:   time.Unix(1767225600, 0).UTC(),
		Location:    "Riverside",
		Price:       nip99.Price{Amount: mustAmount(t, "1500.50"), Currency: "XYZ", UpTo: mustAmount(t, "1800")},
		Status:      "active",
		Topics:      []string{"sport", "bicycles"},
		Cells:       []string{"tdr", "tdr1"},
		Namespaces:  []string{"listing"},
		Labels:      []nip99.Label{{Value: "negotiable", Namespace: "listing"}},
		Images:      []nip99.Image{{URL: photo, Tag: "image"}, {URL: photo, Tag: "imeta"}},
		Specs: []nip99.Spec{{Name: "frame", Values: []string{"56"}}, {Name: "colours", Values: []string{"blue"}},
			{Name: "colours", Values: []string{"red"}}},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}
}

func TestReadLeavesOutWhatTheListingDoesntGive(t *testing.T) {
	bare := nostr.Event{PubKey: seller, Kind: 30403, Tags: [][]string{{"d", "x"}}}
	got, err := read(t, bare)
	if err != nil {
		t.Fatalf("got %v, want no error", err)
	}
	want := nip99.Listing{Address: nostr.Address{Kind: 30403, PubKey: seller, Identifier: "x"}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}
	if got.Price.IsZero() != true || !got.Published.IsZero() {
		t.Errorf("a listing with no price and no date gives the zero Price and the zero Time")
	}
}

func TestReadGivesAFrequencyAndALabelInTheDefaultNamespace(t *testing.T) {
	got, err := read(t, listing([]string{"price", "15", "XYZ", "month"}, []string{"l", "shared"}))
	if err != nil {
		t.Fatalf("got %v, want no error", err)
	}
	want := nip99.Price{Amount: mustAmount(t, "15"), Currency: "XYZ", Frequency: "month", UpTo: mustAmount(t, "1800")}
	if got.Price != want {
		t.Errorf("got %+v, want %+v", got.Price, want)
	}
	if want := (nip99.Label{Value: "shared", Namespace: "ugc"}); got.Labels[len(got.Labels)-1] != want {
		t.Errorf("got %+v, want %+v: an l with no mark is in NIP-32's ugc", got.Labels[len(got.Labels)-1], want)
	}
}

// A price's upper amount, price_max, belongs to its price: it's read beside a price that reads well, and gives
// nothing beside none, as the kits read it. A malformed price leaves out its upper amount with it.
func TestReadGivesAnUpperAmountOnlyWithAPrice(t *testing.T) {
	withoutPrice := listing()
	withoutPrice.Tags = slices.DeleteFunc(withoutPrice.Tags, func(tag []string) bool { return tag[0] == "price" })
	for _, more := range [][]string{{"price_max", "1800"}, {"price_max", "2e3"}, {"price_max", ""}} {
		// Each alone, then after the listing's own, so given twice.
		alone := withoutPrice
		alone.Tags = append(slices.DeleteFunc(slices.Clone(withoutPrice.Tags),
			func(tag []string) bool { return tag[0] == "price_max" }), more)
		doubled := withoutPrice
		doubled.Tags = append(slices.Clone(withoutPrice.Tags), more)
		for _, event := range []nostr.Event{alone, doubled} {
			got, err := read(t, event)
			if err != nil || !got.Price.IsZero() {
				t.Errorf("Read of the upper amounts of %v with no price = %+v, %v; want no price and no error", event.Tags,
					got.Price, err)
			}
		}
	}
	for _, upTo := range []string{"1800", "2e3"} {
		got, err := read(t, listing([]string{"price", "-5", "XYZ"}, []string{"price_max", upTo}))
		if problem, _ := errors.AsType[nip99.Errors](err); !got.Price.IsZero() ||
			!slices.Equal(problem, nip99.Errors{{Field: "price", Problem: nip99.NotAPrice}}) {
			t.Errorf("Read of the upper amount %q beside a malformed price = %+v, %v; want no price, and the price's fault "+
				"alone", upTo, got.Price, err)
		}
	}
	got, err := read(t, listing([]string{"price", "1200", "XYZ"}, []string{"price_max", "1200"}))
	if want := (nip99.Price{Amount: mustAmount(t, "1200"), Currency: "XYZ", UpTo: mustAmount(t, "1200")}); err != nil ||
		got.Price != want {
		t.Errorf("Read of an upper amount the same as the amount = %+v, %v; want %+v", got.Price, err, want)
	}
}

// A spec names an attribute and gives its value, or a choice's option: a tag of the kits' own. One with no
// attribute's name or no value gives nothing, as the kits read it.
func TestReadGivesTheSpecsThatNameAnAttributeAndAValue(t *testing.T) {
	got, err := read(t, listing([]string{"spec", "deposit", "50", "XYZ"}, []string{"spec", "", "56"},
		[]string{"spec", "boxed"}, []string{"spec"}))
	if err != nil {
		t.Fatalf("got %v, want no error", err)
	}
	want := []nip99.Spec{{Name: "frame", Values: []string{"56"}}, {Name: "colours", Values: []string{"blue"}},
		{Name: "colours", Values: []string{"red"}}, {Name: "deposit", Values: []string{"50", "XYZ"}}}
	if !reflect.DeepEqual(got.Specs, want) {
		t.Errorf("got %+v, want %+v", got.Specs, want)
	}
}

func TestReadRefusesMalformedFields(t *testing.T) {
	tests := []struct {
		name  string
		event nostr.Event
		field string
		want  nip99.Problem
	}{
		{"a regular kind", nostr.Event{PubKey: seller, Kind: 1, Tags: [][]string{{"d", "x"}}}, "kind",
			nip99.NotAddressable},
		{"two d", added([]string{"d", "other"}), "d", nip99.Repeated},
		{"two titles", added([]string{"title", "Another"}), "title", nip99.Repeated},
		{"two summaries", added([]string{"summary", "Another"}), "summary", nip99.Repeated},
		{"two locations", added([]string{"location", "Elsewhere"}), "location", nip99.Repeated},
		{"two statuses", added([]string{"status", "sold"}), "status", nip99.Repeated},
		{"two prices", added([]string{"price", "1", "XYZ"}), "price", nip99.Repeated},
		{"two dates", added([]string{"published_at", "1"}), "published_at", nip99.Repeated},
		{"two upper amounts", added([]string{"price_max", "1900"}), "price_max", nip99.Repeated},
		{"an upper amount with an exponent", listing([]string{"price_max", "2e3"}), "price_max", nip99.NotAnAmount},
		{"an upper amount with a currency", listing([]string{"price_max", "1800 XYZ"}), "price_max",
			nip99.NotAnAmount},
		{"an upper amount before another field's fault", listing([]string{"price_max", "2e3"}, []string{"status", ""}),
			"price_max", nip99.NotAnAmount},
		{"a date with a sign", listing([]string{"published_at", "+1767225600"}), "published_at", nip99.NotADate},
		{"a date with a leading zero", listing([]string{"published_at", "01767225600"}), "published_at",
			nip99.NotADate},
		{"a date past 2^53 − 1", listing([]string{"published_at", "9007199254740992"}), "published_at",
			nip99.NotADate},
		{"a price with no currency", listing([]string{"price", "100"}), "price", nip99.NotAPrice},
		{"a price with an exponent", listing([]string{"price", "1e3", "XYZ"}), "price", nip99.NotAPrice},
		{"a price with a sign", listing([]string{"price", "-5", "XYZ"}), "price", nip99.NotAPrice},
		{"a price with a comma", listing([]string{"price", "1,500", "XYZ"}), "price", nip99.NotAPrice},
		{"a price with a leading zero", listing([]string{"price", "0100", "XYZ"}), "price", nip99.NotAPrice},
		{"a price with a bare point", listing([]string{"price", "100.", "XYZ"}), "price", nip99.NotAPrice},
		{"a price with spaces", listing([]string{"price", " 100", "XYZ"}), "price", nip99.NotAPrice},
		{"a currency of two letters", listing([]string{"price", "100", "XY"}), "price", nip99.NotAPrice},
		{"a currency with a space", listing([]string{"price", "100", "X YZ"}), "price", nip99.NotAPrice},
		{"a frequency in capitals", listing([]string{"price", "100", "XYZ", "Month"}), "price", nip99.NotAPrice},
		{"a price with five values", listing([]string{"price", "100", "XYZ", "month", "extra"}), "price",
			nip99.NotAPrice},
		{"an empty status", listing([]string{"status", ""}), "status", nip99.NotAWord},
		{"a status in capitals", listing([]string{"status", "Sold"}), "status", nip99.NotAWord},
		{"an empty topic", listing([]string{"t", ""}), "t", nip99.Empty},
		{"a cell with an a", listing([]string{"g", "tdra"}), "g", nip99.NotACell},
		{"a cell in capitals", listing([]string{"g", "TDR"}), "g", nip99.NotACell},
		{"an empty namespace", listing([]string{"L", ""}), "L", nip99.Empty},
		{"an empty label", listing([]string{"l", "", "listing"}), "l", nip99.Empty},
		{"an empty mark", listing([]string{"l", "used", ""}), "l", nip99.Empty},
		{"an image with no scheme", listing([]string{"image", "blobs.example.org/x.jpg"}), "image", nip99.NotAURL},
		{"an image on ftp", listing([]string{"image", "ftp://blobs.example.org/x.jpg"}), "image", nip99.NotAURL},
		{"an image with no host", listing([]string{"image", "https:///x.jpg"}), "image", nip99.NotAURL},
		{"an image with a port and no host", listing([]string{"image", "https://:443/x.jpg"}), "image",
			nip99.NotAURL},
		{"an image with a user", listing([]string{"image", "https://user@blobs.example.org/x.jpg"}), "image",
			nip99.NotAURL},
		{"an imeta with no url", listing([]string{"imeta", "m image/jpeg"}), "imeta", nip99.NotMediaInfo},
		{"an imeta with two urls", listing([]string{"imeta", "url " + photo, "url " + photo}), "imeta",
			nip99.NotMediaInfo},
		{"an imeta field with no value", listing([]string{"imeta", "url " + photo, "alt"}), "imeta",
			nip99.NotMediaInfo},
		{"an imeta url that isn't one", listing([]string{"imeta", "url not a url"}), "imeta", nip99.NotMediaInfo},
		{"an imeta with two x", listing([]string{"imeta", "url " + photo, "x " + photoHash, "x " + photoHash}),
			"imeta", nip99.NotMediaInfo},
		{"an imeta thumb that isn't a URL", listing([]string{"imeta", "url " + photo, "thumb not a url"}), "imeta",
			nip99.NotMediaInfo},
		{"an imeta thumb with a port and no host", listing([]string{"imeta", "url " + photo, "thumb http://:80"}),
			"imeta", nip99.NotMediaInfo},
		{"an imeta image with a user", listing([]string{"imeta", "url " + photo,
			"image https://user@blobs.example.org/x.jpg"}), "imeta", nip99.NotMediaInfo},
		{"an imeta fallback on ftp", listing([]string{"imeta", "url " + photo,
			"fallback ftp://mirror.example.net/" + photoHash}), "imeta", nip99.NotMediaInfo},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := read(t, test.event)
			faults, isFaults := errors.AsType[nip99.Errors](err)
			if !isFaults {
				t.Fatalf("got %v, want nip99.Errors", err)
			}
			if got, found := faults.Of(test.field); !found || got != test.want {
				t.Errorf("got %v (%v) for %s in %v, want %v", got, found, test.field, faults, test.want)
			}
		})
	}
}

func TestReadKeepsTheFieldsThatReadWell(t *testing.T) {
	got, err := read(t, listing([]string{"g", "TDR"}, []string{"g", ""}, []string{"price", "-5", "XYZ"}))
	faults, _ := errors.AsType[nip99.Errors](err)
	if len(faults) != 2 {
		t.Fatalf("got %v, want one fault for g and one for price", err)
	}
	if got.Title != "A blue bicycle" || !slices.Equal(got.Topics, []string{"sport", "bicycles"}) {
		t.Errorf("got %+v, want the fields that read well", got)
	}
	if got.Cells != nil || !got.Price.IsZero() {
		t.Errorf("got cells %v and price %+v, want none for the fields that didn't read", got.Cells, got.Price)
	}
}

func TestReadGivesAnImetasHashAndTheAddressesAClientMayLoadInItsPlace(t *testing.T) {
	const (
		mirror  = "https://mirror.example.net/" + photoHash
		thumb   = "https://blobs.example.org/thumb.jpg"
		preview = "http://blobs.example.org/preview.jpg"
		other   = "https://other.example.net/photo.jpg"
	)
	got, err := read(t, listing([]string{"imeta", "url " + photo, "fallback " + mirror, "x " + photoHash,
		"thumb " + thumb, "m image/jpeg", "image " + preview, "fallback " + other}))
	if err != nil {
		t.Fatalf("got %v, want no error", err)
	}
	want := nip99.Image{URL: photo, Tag: "imeta", Hash: photoHash, Alternates: []string{mirror, thumb, preview, other}}
	if last := got.Images[len(got.Images)-1]; !reflect.DeepEqual(last, want) {
		t.Errorf("got %+v, want %+v", last, want)
	}
}

func TestReadLeavesOutOnlyTheMalformedTagsPhotos(t *testing.T) {
	tests := []struct {
		name string
		bad  [][]string // added to the listing's own image and imeta, both of the same photo
		want []nip99.Image
	}{
		{"a malformed imeta", [][]string{{"imeta", "m image/jpeg"}}, []nip99.Image{{URL: photo, Tag: "image"}}},
		{"a malformed image", [][]string{{"image", "not a url"}}, []nip99.Image{{URL: photo, Tag: "imeta"}}},
		{"both malformed", [][]string{{"image", "not a url"}, {"imeta", "m image/jpeg"}}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := read(t, listing(test.bad...))
			if faults, _ := errors.AsType[nip99.Errors](err); len(faults) != len(test.bad) {
				t.Fatalf("got %v, want one fault for each malformed tag", err)
			}
			if !reflect.DeepEqual(got.Images, test.want) {
				t.Errorf("got %+v, want %+v", got.Images, test.want)
			}
		})
	}
}

func TestErrorsNameFieldsNotValues(t *testing.T) {
	event := listing([]string{"price", "a secret price", "XYZ"})
	event.Tags = append(event.Tags, []string{"title", "a secret title"})
	_, err := read(t, event)
	text := err.Error()
	if !strings.Contains(text, "price") || !strings.Contains(text, "title") || strings.Contains(text, "secret") {
		t.Errorf("got %q, want the fields at fault and none of what they hold", text)
	}
}

func TestErrorsOfAFieldThatReadWell(t *testing.T) {
	var none nip99.Errors
	if _, found := none.Of("price"); found {
		t.Error("no errors give no fault for any field")
	}
}

// mustAmount reads text as an amount, or fails the test.
func mustAmount(t *testing.T, text string) nip99.Amount {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzParseAmount", []byte(text))
	amount, err := nip99.ParseAmount(text)
	if err != nil {
		t.Fatalf("%q: %v", text, err)
	}
	return amount
}

func TestValidStatusTakesTheWordsAListingGives(t *testing.T) {
	for _, text := range []string{"active", "sold", "on-hold", "2nd", strings.Repeat("a", 32)} {
		if !nip99.ValidStatus(text) {
			t.Errorf("%q: got not a status, want one", text)
		}
	}
	for _, text := range []string{"", "Sold", "sold out", "sold.", strings.Repeat("a", 33)} {
		if nip99.ValidStatus(text) {
			t.Errorf("%q: got a status, want none", text)
		}
	}
	for _, text := range []string{"sold", "Sold", "sold out"} {
		_, err := read(t, listing([]string{"status", text}))
		faults, _ := errors.AsType[nip99.Errors](err)
		if _, bad := faults.Of("status"); bad == nip99.ValidStatus(text) {
			t.Errorf("%q: Read and ValidStatus disagree", text)
		}
	}
}

func TestValidFrequencyTakesTheWordsAPriceGives(t *testing.T) {
	for _, text := range []string{"month", "day", "2-weeks", strings.Repeat("a", 32)} {
		if !nip99.ValidFrequency(text) {
			t.Errorf("%q: got not a frequency, want one", text)
		}
	}
	for _, text := range []string{"", "Month", "per month", "month.", strings.Repeat("a", 33)} {
		if nip99.ValidFrequency(text) {
			t.Errorf("%q: got a frequency, want none", text)
		}
	}
	for _, text := range []string{"month", "Month"} {
		_, err := read(t, listing([]string{"price", "1", "XYZ", text}))
		faults, _ := errors.AsType[nip99.Errors](err)
		if _, bad := faults.Of("price"); bad == nip99.ValidFrequency(text) {
			t.Errorf("%q: Read and ValidFrequency disagree", text)
		}
	}
}
