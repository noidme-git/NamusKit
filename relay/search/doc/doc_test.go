package doc_test

import (
	"bytes"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// seller is the made-up key of every listing here: a Builder checks no signature.
var seller = strings.Repeat("ab", 32)

// namespace is a made-up catalogue's label namespace.
const namespace = "shop"

// keys stands in for relay/fold's keys: lower case, and split at anything but a letter or a digit.
func keys(text string) []string {
	return strings.FieldsFunc(strings.ToLower(text), func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r)
	})
}

// listing is a classified listing with every field a Doc reads, written as phones write one, with each tag in extra
// replacing the listing's tag of its name, or added when the listing has none, or when the name is one a listing
// gives many of (t, g, L and l).
func listing(extra ...[]string) nostr.Event {
	tags := [][]string{
		{"d", "drill-7"},
		{"title", "Cordless drill"},
		{"summary", "Barely used"},
		{"published_at", "1767225600"},
		{"expiration", "1769817600"},
		{"location", "Riverside"},
		{"price", "1500.50", "XYZ"},
		{"status", "active"},
		{"t", "tools"},
		{"t", "drills"},
		{"g", "tdr1"},
		{"g", "tdr1w"},
		{"L", namespace},
		{"l", "power:cordless", namespace},
		{"l", "boxed", namespace},
	}
	for _, tag := range extra {
		many := slices.Contains([]string{"t", "g", "L", "l"}, tag[0])
		if index := slices.IndexFunc(tags, func(t []string) bool { return t[0] == tag[0] }); index >= 0 && !many {
			tags[index] = tag
			continue
		}
		tags = append(tags, tag)
	}
	return nostr.Event{ID: strings.Repeat("01", 32), PubKey: seller, CreatedAt: 1767312000, Kind: 30402, Tags: tags,
		Content: "Two batteries, one charger."}
}

// added is listing with tag added after its own, even one of a name it gives once.
func added(tag []string) nostr.Event {
	event := listing()
	event.Tags = append(event.Tags, tag)
	return event
}

// listingsSpec is a Spec for NIP-99's listings that hides sold ones.
func listingsSpec() doc.Spec {
	return doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{"sold"}}
}

// newBuilder makes a Builder for listingsSpec in namespace, failing the test when it can't.
func newBuilder(t *testing.T) doc.Builder {
	t.Helper()
	builder, err := doc.NewBuilder(listingsSpec(), namespace, keys)
	if err != nil {
		t.Fatalf("NewBuilder: %v", err)
	}
	return builder
}

// docOf makes the document of event with builder, as every unit test here does, once the seeds of FuzzStored hold
// the event's JSON.
func docOf(t *testing.T, builder doc.Builder, event nostr.Event) (doc.Doc, error) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzStored", nostrtest.JSON(event))
	return builder.Doc(event)
}

// storedDoc makes the document of the event whose JSON is raw with builder, once the seeds of FuzzStored hold raw.
func storedDoc(t *testing.T, builder doc.Builder, raw []byte) (doc.Doc, error) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzStored", raw)
	return builder.Stored(raw)
}

func TestAMalformedListingIsSkippedAndCounted(t *testing.T) {
	builder := newBuilder(t)
	events := []nostr.Event{
		listing(),
		listing([]string{"price", "1,500", "XYZ"}),
		listing([]string{"published_at", "soon"}),
		added([]string{"title", "A second title"}),
		listing([]string{"expiration", "tomorrow"}),
		added([]string{"expiration", "1769817600"}),
		listing([]string{"g", "not a cell"}),
		listing(),
	}
	skipped := map[doc.Reason]int{}
	made := 0
	for index, event := range events {
		d, err := docOf(t, builder, event)
		if err == nil {
			made++
			continue
		}
		skip, isSkip := errors.AsType[doc.Skip](err)
		if !isSkip {
			t.Fatalf("event %d: got %T, want a doc.Skip", index, err)
		}
		if !slices.Contains(doc.Reasons(), skip.Reason) {
			t.Errorf("event %d: reason %q isn't one doc.Reasons gives", index, skip.Reason)
		}
		if d.ID != "" {
			t.Errorf("event %d: a skipped event gave a doc", index)
		}
		for _, held := range []string{"1,500", "soon", "A second title", "tomorrow", "not a cell"} {
			if strings.Contains(err.Error(), held) {
				t.Errorf("event %d: the skip's text repeats what a field holds", index)
			}
		}
		skipped[skip.Reason]++
	}
	if made != 2 || len(skipped) != 1 || skipped[doc.Malformed] != 6 {
		t.Errorf("got %d docs and skips %v, want 2 docs and 6 skipped as %q", made, skipped, doc.Malformed)
	}
}

// amount reads text as a price's amount, failing the test when it isn't one.
func amount(t *testing.T, text string) nip99.Amount {
	t.Helper()
	a, err := nip99.ParseAmount(text)
	if err != nil {
		t.Fatalf("ParseAmount(%q): %v", text, err)
	}
	return a
}

func TestADocHoldsWhatSearchReads(t *testing.T) {
	got, err := docOf(t, newBuilder(t), listing())
	if err != nil {
		t.Fatalf("got %v, want a doc", err)
	}
	want := doc.Doc{
		ID:        strings.Repeat("01", 32),
		Address:   nostr.Address{Kind: 30402, PubKey: seller, Identifier: "drill-7"},
		Created:   time.Unix(1767312000, 0).UTC(),
		Published: time.Unix(1767225600, 0).UTC(),
		Expires:   time.Unix(1769817600, 0).UTC(),
		Status:    "active",
		Price:     nip99.Price{Amount: amount(t, "1500.50"), Currency: "XYZ"},
		Topics:    []string{"tools", "drills"},
		Cells:     []string{"tdr1", "tdr1w"},
		Labels:    []string{"power:cordless", "boxed"},
		Words: map[doc.Field][]string{
			doc.Title:      {"cordless", "drill"},
			doc.Summary:    {"barely", "used"},
			doc.Content:    {"two", "batteries", "one", "charger"},
			doc.Location:   {"riverside"},
			doc.Attributes: {"cordless", "boxed"},
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got  %+v\nwant %+v", got, want)
	}
}

func TestTheSpecHidesItsStatuses(t *testing.T) {
	tests := []struct {
		name   string
		hide   []string
		status []string // the listing's status tag; nil for none
		want   bool
	}{
		{"sold, hidden", []string{"sold"}, []string{"status", "sold"}, true},
		{"active, shown", []string{"sold"}, []string{"status", "active"}, false},
		{"no status, shown", []string{"sold"}, nil, false},
		{"one of two hidden", []string{"sold", "reserved"}, []string{"status", "reserved"}, true},
		{"a spec that hides none", nil, []string{"status", "sold"}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			builder, err := doc.NewBuilder(doc.Spec{Kinds: []nostr.Kind{30402}, Hide: test.hide}, namespace, keys)
			if err != nil {
				t.Fatalf("NewBuilder: %v", err)
			}
			event := listing()
			event.Tags = slices.DeleteFunc(event.Tags, func(tag []string) bool { return tag[0] == "status" })
			if test.status != nil {
				event.Tags = append(event.Tags, test.status)
			}
			d, err := docOf(t, builder, event)
			if err != nil {
				t.Fatalf("got %v, want a doc", err)
			}
			if d.Hidden != test.want {
				t.Errorf("got Hidden %v, want %v", d.Hidden, test.want)
			}
		})
	}
}

func TestPublishedIsPublishedAtNeverCreatedAt(t *testing.T) {
	created := time.Unix(1767312000, 0).UTC() // listing's created_at
	tests := []struct {
		name      string
		published []string // the listing's published_at tag; nil for none
		want      time.Time
	}{
		{"before its version", []string{"published_at", "1767225600"}, time.Unix(1767225600, 0).UTC()},
		{"at its version", []string{"published_at", "1767312000"}, created},
		{"a second after its version: none, never its created_at", []string{"published_at", "1767312001"}, time.Time{}},
		{"years after its version: none, never its created_at", []string{"published_at", "4102444800"}, time.Time{}},
		{"none, never its created_at", nil, time.Time{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := listing()
			event.Tags = slices.DeleteFunc(event.Tags, func(tag []string) bool { return tag[0] == "published_at" })
			if test.published != nil {
				event.Tags = append(event.Tags, test.published)
			}
			d, err := docOf(t, newBuilder(t), event)
			if err != nil {
				t.Fatalf("got %v, want a doc", err)
			}
			if !d.Published.Equal(test.want) || d.Published.IsZero() != test.want.IsZero() {
				t.Errorf("got Published %v, want %v", d.Published, test.want)
			}
		})
	}
}

// Bumping, an edit made to move a listing up a search, is the abuse to design for. The write policy can keep the
// first version's published_at on every version, whatever date it says; then a version made 14 days later must give
// the same Published, or each edit would rank as newly published.
func TestAnEditMadeLaterGivesTheSamePublished(t *testing.T) {
	const first, edit = int64(1767312000), int64(1767312000 + 14*24*60*60) // the two versions' created_at
	tests := []struct {
		name      string
		published string // the published_at both versions say
	}{
		{"published before its first version", "1767225600"},
		{"published at its first version", "1767312000"},
		{"a date after both versions", "4102444800"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			builder := newBuilder(t)
			version := func(created int64) doc.Doc {
				event := listing([]string{"published_at", test.published})
				event.CreatedAt = created
				d, err := docOf(t, builder, event)
				if err != nil {
					t.Fatalf("got %v, want a doc", err)
				}
				return d
			}
			before, after := version(first), version(edit)
			if !after.Published.Equal(before.Published) || after.Published.IsZero() != before.Published.IsZero() {
				t.Errorf("the edit moved Published from %v to %v", before.Published, after.Published)
			}
		})
	}
}

func TestAKindTheSpecDoesntSearchIsSkipped(t *testing.T) {
	draft := listing()
	draft.Kind = 30403
	_, err := docOf(t, newBuilder(t), draft)
	skip, isSkip := errors.AsType[doc.Skip](err)
	if !isSkip || skip.Reason != doc.OtherKind {
		t.Errorf("got %v, want a doc.Skip for %q", err, doc.OtherKind)
	}
}

// stored is listing() as a relay may have stored it, signed and written with spaces and line breaks, as no writer
// of this module writes one: what a document made of it keeps is these bytes, never the event written again.
func stored(t *testing.T) []byte {
	t.Helper()
	event := listing()
	event.Sig = strings.Repeat("cd", 64)
	written, err := event.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	var indented bytes.Buffer
	if err := json.Indent(&indented, written, "", "  "); err != nil {
		t.Fatal(err)
	}
	return indented.Bytes()
}

func TestAStoredEventsDocKeepsItsBytesAsTheyCame(t *testing.T) {
	builder := newBuilder(t)
	raw := stored(t)
	got, err := storedDoc(t, builder, raw)
	if err != nil {
		t.Fatalf("got %v, want a doc", err)
	}
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		t.Fatal(err)
	}
	want, err := docOf(t, builder, event)
	if err != nil {
		t.Fatal(err)
	}
	if want.Event != nil {
		t.Errorf("a doc Doc made carries bytes: %q", want.Event)
	}
	want.Event = stored(t)
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got  %+v\nwant %+v", got, want)
	}
	raw[0] = ' ' // a reader's buffer, which it fills again with the next event
	if !bytes.Equal(got.Event, want.Event) {
		t.Errorf("the doc's bytes changed with the caller's: %q", got.Event)
	}
}

func TestAnEventReadFromItsBytesMakesTheDocItsBytesMake(t *testing.T) {
	builder := newBuilder(t)
	raw := stored(t)
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		t.Fatal(err)
	}
	got, err := builder.StoredEvent(event, raw)
	if err != nil {
		t.Fatalf("got %v, want a doc", err)
	}
	want, err := storedDoc(t, builder, raw)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got  %+v\nwant %+v", got, want)
	}
	other := event
	other.Kind = 30403
	if _, err := builder.StoredEvent(other, raw); !isSkipFor(err, doc.OtherKind) {
		t.Errorf("an event of a kind the Spec doesn't search: got %v, want a doc.Skip for %q", err, doc.OtherKind)
	}
	malformed := event
	malformed.Tags = append(malformed.Tags, []string{"expiration", "soon"})
	if _, err := builder.StoredEvent(malformed, raw); !isSkipFor(err, doc.Malformed) {
		t.Errorf("an event whose expiration isn't a date: got %v, want a doc.Skip for %q", err, doc.Malformed)
	}
}

// isSkipFor reports whether err is a doc.Skip for reason.
func isSkipFor(err error, reason doc.Reason) bool {
	skip, isSkip := errors.AsType[doc.Skip](err)
	return isSkip && skip.Reason == reason
}

func TestBytesThatArentAStoredListingAreSkipped(t *testing.T) {
	draft := listing()
	draft.Kind = 30403
	draft.Sig = strings.Repeat("cd", 64)
	other, err := draft.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		raw  []byte
		want doc.Reason
	}{
		{"no bytes", nil, doc.Malformed},
		{"bytes that aren't JSON", []byte(`{"kind":30402,`), doc.Malformed},
		{"an event with no signature", []byte(`{"kind":30402,"content":"Cordless drill"}`), doc.Malformed},
		{"an event of a kind the Spec doesn't search", other, doc.OtherKind},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			d, err := storedDoc(t, newBuilder(t), test.raw)
			skip, isSkip := errors.AsType[doc.Skip](err)
			if !isSkip || skip.Reason != test.want {
				t.Fatalf("got %v, want a doc.Skip for %q", err, test.want)
			}
			if d.ID != "" || d.Event != nil {
				t.Errorf("a skipped event gave a doc")
			}
			if strings.Contains(err.Error(), "Cordless drill") {
				t.Errorf("the skip's text repeats what the event holds")
			}
		})
	}
}

func TestLabelsComeFromTheConfiguredNamespace(t *testing.T) {
	event := listing()
	event.Tags = slices.DeleteFunc(event.Tags, func(tag []string) bool { return tag[0] == "L" || tag[0] == "l" })
	event.Tags = append(event.Tags, []string{"L", namespace}, []string{"l", "power:cordless", namespace},
		[]string{"L", "other"}, []string{"l", "colour:red", "other"}, []string{"l", "handmade"})
	tests := []struct {
		name       string
		namespace  string
		labels     []string
		attributes []string
	}{
		{"the catalogue's namespace", namespace, []string{"power:cordless"}, []string{"cordless"}},
		{"another namespace", "other", []string{"colour:red"}, []string{"red"}},
		{"NIP-32's ugc, for labels with no mark", "ugc", []string{"handmade"}, []string{"handmade"}},
		{"a namespace no label is in", "none", nil, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			builder, err := doc.NewBuilder(listingsSpec(), test.namespace, keys)
			if err != nil {
				t.Fatalf("NewBuilder: %v", err)
			}
			d, err := docOf(t, builder, event)
			if err != nil {
				t.Fatalf("got %v, want a doc", err)
			}
			if !slices.Equal(d.Labels, test.labels) || !slices.Equal(d.Words[doc.Attributes], test.attributes) {
				t.Errorf("got labels %q and attributes %q, want %q and %q", d.Labels, d.Words[doc.Attributes],
					test.labels, test.attributes)
			}
		})
	}
}

// A price's band labels say which exact labels find the listing, and are no words of it: a search for a number doesn't
// find every listing in the band that number starts.
func TestAPricesBandLabelsAddNoWords(t *testing.T) {
	event := listing([]string{"price_max", "2500"}, []string{"l", "price:XYZ:1000", namespace},
		[]string{"l", "price:XYZ:2000", namespace})
	d, err := docOf(t, newBuilder(t), event)
	if err != nil {
		t.Fatalf("got %v, want a doc", err)
	}
	if want := []string{"power:cordless", "boxed", "price:XYZ:1000", "price:XYZ:2000"}; !slices.Equal(d.Labels, want) {
		t.Errorf("got labels %q, want %q", d.Labels, want)
	}
	if want := []string{"cordless", "boxed"}; !slices.Equal(d.Words[doc.Attributes], want) {
		t.Errorf("got the attributes' words %q, want %q", d.Words[doc.Attributes], want)
	}
}

func TestNewBuilderRefusesASpecNoRelayCanRun(t *testing.T) {
	tests := []struct {
		name string
		spec doc.Spec
		want strict.Errors
	}{
		{"no kinds", doc.Spec{}, strict.Errors{{Path: "$.kinds", Problem: doc.NoKinds}}},
		{"a regular kind", doc.Spec{Kinds: []nostr.Kind{1}},
			strict.Errors{{Path: "$.kinds[0]", Problem: doc.NotAddressable}}},
		{"a replaceable kind", doc.Spec{Kinds: []nostr.Kind{30402, 10000}},
			strict.Errors{{Path: "$.kinds[1]", Problem: doc.NotAddressable}}},
		{"a kind twice", doc.Spec{Kinds: []nostr.Kind{30402, 30402}},
			strict.Errors{{Path: "$.kinds[1]", Problem: doc.Repeated}}},
		{"an empty status", doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{""}},
			strict.Errors{{Path: "$.hide[0]", Problem: doc.NotAStatus}}},
		{"a status in capitals", doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{"sold", "Sold"}},
			strict.Errors{{Path: "$.hide[1]", Problem: doc.NotAStatus}}},
		{"a status twice", doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{"sold", "sold"}},
			strict.Errors{{Path: "$.hide[1]", Problem: doc.Repeated}}},
		{"every fault at once", doc.Spec{Kinds: []nostr.Kind{1}, Hide: []string{"sold out"}},
			strict.Errors{{Path: "$.kinds[0]", Problem: doc.NotAddressable}, {Path: "$.hide[0]", Problem: doc.NotAStatus}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := doc.NewBuilder(test.spec, namespace, keys)
			got, _ := errors.AsType[strict.Errors](err)
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestNewBuilderNeedsANamespaceAndAKeyFunction(t *testing.T) {
	if _, err := doc.NewBuilder(listingsSpec(), "", keys); !errors.Is(err, doc.ErrNamespace) {
		t.Errorf("no namespace: got %v, want %v", err, doc.ErrNamespace)
	}
	if _, err := doc.NewBuilder(listingsSpec(), namespace, nil); !errors.Is(err, doc.ErrWordKeys) {
		t.Errorf("no key function: got %v, want %v", err, doc.ErrWordKeys)
	}
}
