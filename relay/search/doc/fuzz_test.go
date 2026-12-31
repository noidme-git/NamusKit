package doc_test

import (
	"bytes"
	"errors"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// skipByTheDoc is why Stored's doc says it skips the event whose JSON is raw, read with the readers the doc names,
// or empty for an event it makes a document of.
func skipByTheDoc(raw []byte) (nostr.Event, doc.Reason) {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return nostr.Event{}, doc.Malformed
	}
	_, malformed := nip99.Read(event)
	_, _, notADate := event.Expiration()
	switch {
	case event.Kind != 30402:
		return event, doc.OtherKind
	case malformed != nil || notADate != nil:
		return event, doc.Malformed
	}
	return event, ""
}

// dateOf is the date event's one tag named name gives, in seconds, or the zero Time when it gives none.
func dateOf(event nostr.Event, name string) time.Time {
	values := event.TagValues(name)
	if len(values) == 0 {
		return time.Time{}
	}
	seconds, _ := strconv.ParseInt(values[0], 10, 64)
	return time.Unix(seconds, 0).UTC()
}

// checkDoc holds a document to Doc's doc, from the event's own tags, apart from the code: each of its values is the
// one its tag gives, a published_at after the event's created_at is none, its labels are those marked with the
// namespace, and each field's words are the keys of its text, an attribute's text being its label's value, or its
// name for a flag, and a price's band label adding none.
func checkDoc(t *testing.T, got doc.Doc, event nostr.Event) {
	t.Helper()
	first := func(name string) string {
		if values := event.TagValues(name); len(values) > 0 {
			return values[0]
		}
		return ""
	}
	published := dateOf(event, "published_at")
	if published.Unix() > event.CreatedAt {
		published = time.Time{}
	}
	var labels, attributes []string
	for _, tag := range event.Tags {
		if len(tag) > 2 && tag[0] == "l" && tag[2] == namespace {
			labels = append(labels, tag[1])
			name, value, hasValue := strings.Cut(tag[1], ":")
			if !hasValue {
				value = name
			}
			if name != "price" { // a price's band, no attribute
				attributes = append(attributes, keys(value)...)
			}
		}
	}
	words := map[doc.Field][]string{doc.Title: keys(first("title")), doc.Summary: keys(first("summary")),
		doc.Content: keys(event.Content), doc.Location: keys(first("location")), doc.Attributes: attributes}
	for field, found := range words {
		if len(found) == 0 {
			delete(words, field)
		}
	}
	if len(words) == 0 {
		words = nil
	}
	address, _ := event.Address()
	want := doc.Doc{ID: event.ID, Address: address, Created: time.Unix(event.CreatedAt, 0).UTC(), Published: published,
		Expires: dateOf(event, "expiration"), Status: first("status"), Hidden: first("status") == "sold",
		Price: got.Price, Topics: event.TagValues("t"), Cells: event.TagValues("g"), Labels: labels, Words: words,
		Event: got.Event}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("made  %+v\nwant %+v", got, want)
	}
	if text := got.Price.Amount.String(); text != first("price") {
		t.Errorf("made a price of %q, want %q", text, first("price"))
	}
}

// FuzzStored gives a Builder any bytes as an event a relay stored, and holds Stored to its doc: it skips what its doc
// says it skips (skipByTheDoc), and nothing else, with a reason Reasons lists and the zero Doc; a document it makes
// holds the event's own values (checkDoc) and a copy of its bytes, which make the same document again, as the event
// written again does but for the bytes; and making one allocates no more than the bytes allow. Its seeds hold every
// event a unit test makes a document of.
func FuzzStored(f *testing.F) {
	builder, err := doc.NewBuilder(listingsSpec(), namespace, keys)
	if err != nil {
		f.Fatal(err)
	}
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, input []byte) {
		raw := bytes.Clone(input)
		var got doc.Doc
		var err error
		// Each word costs its key and the words' list a few words of memory, and a word is two bytes at least.
		if grown := testkit.Measure(func() { got, err = builder.Stored(raw) }).Bytes; grown > uint64(128*len(raw)+128<<10) {
			t.Errorf("reading %d bytes allocated %d", len(raw), grown)
		}
		event, reason := skipByTheDoc(raw)
		if reason != "" {
			skip, isSkip := errors.AsType[doc.Skip](err)
			if !isSkip || skip.Reason != reason || !slices.Contains(doc.Reasons(), reason) {
				t.Fatalf("got %v, want a Skip for %q", err, reason)
			}
			if !reflect.DeepEqual(got, doc.Doc{}) {
				t.Errorf("a skipped event gave %+v", got)
			}
			if refusals, isRefusal := errors.AsType[strict.Errors](err); isRefusal {
				testkit.CheckRefusal(t, refusals)
			}
			return
		}
		if err != nil {
			t.Fatalf("got %v, want a document of %s", err, raw)
		}
		checkDoc(t, got, event)
		written, _ := event.MarshalJSON()
		again, errAgain := builder.Stored(got.Event)
		rewritten, errRewritten := builder.Stored(written)
		rewritten.Event = got.Event
		if errAgain != nil || errRewritten != nil || !reflect.DeepEqual(again, got) || !reflect.DeepEqual(rewritten, got) {
			t.Errorf("made %+v; read again %+v, %v; written again %+v, %v", got, again, errAgain, rewritten, errRewritten)
		}
		clear(raw) // the reader's buffer, which it fills with the next event
		if !bytes.Equal(got.Event, input) {
			t.Errorf("the document's bytes are %q, want %q", got.Event, input)
		}
	})
}
