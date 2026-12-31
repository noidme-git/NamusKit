// Package doc makes a search relay's documents (S-1's DocSpec): what an index keeps of each listing it searches,
// made from the listing's event. A Spec says which kinds a relay searches and which statuses it hides until a query
// asks for them; a Builder makes a Doc of each event, reading the listing through package nip99, as every reader of
// listings on a relay does, and its expiry (NIP-40) through package nostr.
//
// A Doc holds a listing's words, as the keys a key function gives (such as relay/fold's), in five fields a ranking
// weighs: its title, summary, content, location, and the values of its attributes' labels in the namespace.
// Beside them it holds what a query's filters and orders read: its facets (its topics, cells and labels), its price,
// when it was published and when it expires, and its status. It holds no photo, and searches no text but its words'
// keys. A document made of the bytes the relay stored an event as (Stored) carries those bytes too, as they came,
// for a search relay to send as they are; nothing here reads them. When it was published is its published_at, never
// the event's created_at, which each edit moves: a published_at after the created_at is no date at all, so a date in
// the future gains a listing nothing, edit after edit.
//
// It trusts the relay's write policy, but checks a listing's shape again: bytes that aren't an event as
// nostr.ParseEvent reads one, an event of a kind its Spec doesn't search, or a listing nip99 finds malformed in any
// field, or with an expiration that isn't one date, is skipped, with a Skip that says why as a Reason, a word a
// program counts it under, and names fields, never what they hold. It checks no signature: the relay checked it.
//
// Pure value code: no I/O, no clock and no logging.
//
// Level: atom.
package doc

import (
	"bytes"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Field is one of the text fields a document holds its words in, which a ranking weighs.
type Field string

// The fields, in the order a document gives them.
const (
	// Title is the listing's title.
	Title Field = "title"
	// Summary is its summary: a short line about it.
	Summary Field = "summary"
	// Content is the event's content: the listing's description.
	Content Field = "content"
	// Location is its location: the place, in its seller's words.
	Location Field = "location"
	// Attributes are the values of its attributes' labels in the namespace, as catalogue.SplitLabel splits a label:
	// "cordless" for the label "power:cordless", and a flag's name, such as "boxed", for a label with no value. A
	// price's labels (catalogue.IsPriceLabel), such as "price:XYZ:100", name bands, not what the listing says, so they
	// add no words: they're in the document's Labels alone.
	Attributes Field = "attributes"
)

// Fields lists every field, in the order a document gives them.
func Fields() []Field {
	return []Field{Title, Summary, Content, Location, Attributes}
}

// Spec says which events a search relay makes documents of: S-1's DocSpec, as a search profile gives it.
type Spec struct {
	// Kinds are the kinds of the listings a relay searches: addressable kinds, such as NIP-99's 30402.
	Kinds []nostr.Kind `json:"kinds"`
	// Hide are the statuses whose listings a search hides until a query asks for them (include:), such as "sold".
	Hide []string `json:"hide"`
}

// WordKeys gives the search keys of the words in text, in the order they're written: the keys a query's words are
// found by, such as relay/fold's tokens' keys, so a query's parser and a Builder key words alike. It gives the same
// keys for the same text, and a Builder skips an empty key.
type WordKeys func(text string) []string

// Builder makes documents of events, by a Spec. Goroutines may share one: nothing changes it after NewBuilder.
type Builder struct {
	spec      Spec
	namespace string
	keys      WordKeys
}

// NewBuilder makes a Builder for spec. namespace is the label namespace (NIP-32) of a listing's attributes, from the
// operator's configuration, such as its catalogue's (catalogue.Catalogue.Namespace), or NIP-32's "ugc" for labels
// with no mark: a label in any other namespace is no attribute, and no facet. keys keys the words of each field.
//
// It refuses no namespace with ErrNamespace and no key function with ErrWordKeys, and else, as a strict.Errors, every
// fault the spec has at once, each at its JSON path: no kinds (NoKinds), a kind that isn't addressable
// (NotAddressable), a status no listing gives (NotAStatus), and a kind or a status given twice (Repeated).
func NewBuilder(spec Spec, namespace string, keys WordKeys) (Builder, error) {
	switch {
	case namespace == "":
		return Builder{}, ErrNamespace
	case keys == nil:
		return Builder{}, ErrWordKeys
	}
	var refusals strict.Collector
	if len(spec.Kinds) == 0 {
		refusals.Refuse("$.kinds", NoKinds)
	}
	for index, kind := range spec.Kinds {
		switch at := "$.kinds[" + strconv.Itoa(index) + "]"; {
		case kind.Class() != nostr.Addressable:
			refusals.Refuse(at, NotAddressable)
		case slices.Contains(spec.Kinds[:index], kind):
			refusals.Refuse(at, Repeated)
		}
	}
	for index, status := range spec.Hide {
		switch at := "$.hide[" + strconv.Itoa(index) + "]"; {
		case !nip99.ValidStatus(status):
			refusals.Refuse(at, NotAStatus)
		case slices.Contains(spec.Hide[:index], status):
			refusals.Refuse(at, Repeated)
		}
	}
	if err := refusals.Err(); err != nil {
		return Builder{}, err
	}
	kept := Spec{Kinds: slices.Clone(spec.Kinds), Hide: slices.Clone(spec.Hide)}
	return Builder{spec: kept, namespace: namespace, keys: keys}, nil
}

// Doc is a listing as a search relay keeps it.
type Doc struct {
	// ID is the event's ID.
	ID string
	// Address is the listing's address: its kind, its author and its d. A newer version of the listing replaces the
	// doc at its address.
	Address nostr.Address
	// Created is the event's created_at: which version of the listing it is. It never ranks: each edit moves it.
	Created time.Time
	// Published is when the listing was first published, as its published_at says; the zero Time when it gives none,
	// or a date after the event's created_at, as no version of a listing is made before the listing was first
	// published. It's never the created_at, which each edit moves.
	Published time.Time
	// Expires is when the listing expires, as its expiration says (NIP-40); the zero Time when it gives none.
	Expires time.Time
	// Status is the listing's status, such as "active" or "sold"; empty when it gives none.
	Status string
	// Hidden reports whether a search hides the listing until a query asks for its status: the Spec hides it.
	Hidden bool
	// Price is the listing's price; the zero Price when it gives none.
	Price nip99.Price
	// Topics are its topics (t), in the event's order.
	Topics []string
	// Cells are its geohash cells (g), in the event's order.
	Cells []string
	// Labels are its labels (l) in the namespace, whole, its attributes' and its price's, such as "power:cordless" and
	// "price:XYZ:100", in the event's order.
	Labels []string
	// Words are the keys of each field's words, in the order the field gives them; a field with no words has none.
	Words map[Field][]string
	// Event is the event's JSON as the relay stored it, byte for byte, as Stored or StoredEvent was given it: what a
	// search relay sends a client (nostr.StoredEventMessage), never written again. Nothing here reads it, and nothing
	// changes it once made. It's nil for a document Doc made.
	Event []byte
}

// Doc makes the document of event, or skips it with a Skip.
func (b Builder) Doc(event nostr.Event) (Doc, error) {
	if !slices.Contains(b.spec.Kinds, event.Kind) {
		return Doc{}, Skip{Reason: OtherKind}
	}
	l, err := nip99.Read(event)
	if err != nil {
		return Doc{}, Skip{Reason: Malformed, Err: err}
	}
	expiration, hasExpiration, err := event.Expiration()
	if err != nil {
		return Doc{}, Skip{Reason: Malformed, Err: err}
	}
	created := time.Unix(event.CreatedAt, 0).UTC()
	published := l.Published
	if published.After(created) {
		published = time.Time{} // no version is made before its listing was first published
	}
	d := Doc{
		ID:        event.ID,
		Address:   l.Address,
		Created:   created,
		Published: published,
		Status:    l.Status,
		Hidden:    slices.Contains(b.spec.Hide, l.Status),
		Price:     l.Price,
		Topics:    l.Topics,
		Cells:     l.Cells,
	}
	if hasExpiration {
		d.Expires = time.Unix(expiration, 0).UTC()
	}
	var attributes []string
	for _, label := range l.Labels {
		if label.Namespace != b.namespace {
			continue
		}
		d.Labels = append(d.Labels, label.Value)
		if catalogue.IsPriceLabel(label.Value) {
			continue
		}
		name, value, hasValue := catalogue.SplitLabel(label.Value)
		if !hasValue {
			value = name // a flag's label is its name
		}
		attributes = append(attributes, value)
	}
	d.Words = b.words(map[Field][]string{
		Title:      {l.Title},
		Summary:    {l.Summary},
		Content:    {l.Description},
		Location:   {l.Location},
		Attributes: attributes,
	})
	return d, nil
}

// Stored makes the document of the event whose JSON is raw, as the relay stored it, or skips it with a Skip. It
// reads the event as nostr.ParseEvent does, and skips bytes it refuses as Malformed; makes the document as Doc does;
// and keeps a copy of raw as the document's Event, so a reader may fill its buffer with the next event at once.
func (b Builder) Stored(raw []byte) (Doc, error) {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return Doc{}, Skip{Reason: Malformed, Err: err}
	}
	return b.StoredEvent(event, bytes.Clone(raw))
}

// StoredEvent makes the document of event as Stored makes that of raw, for a caller that read event from raw already,
// such as a follower that hands on each event with its JSON (package follow's Raw), so raw isn't read twice. raw is
// event's own JSON, as the relay stored it, and the document keeps it as its Event as it is, not a copy: the caller
// writes into it no more.
func (b Builder) StoredEvent(event nostr.Event, raw []byte) (Doc, error) {
	d, err := b.Doc(event)
	if err != nil {
		return Doc{}, err
	}
	d.Event = raw
	return d, nil
}

// words keys each field's texts, in the order Fields gives the fields, leaving out empty keys and fields with no
// words.
func (b Builder) words(texts map[Field][]string) map[Field][]string {
	var words map[Field][]string
	for _, field := range Fields() {
		var keys []string
		for _, text := range texts[field] {
			for _, key := range b.keys(text) {
				if key != "" {
					keys = append(keys, key)
				}
			}
		}
		if len(keys) == 0 {
			continue
		}
		if words == nil {
			words = map[Field][]string{}
		}
		words[field] = keys
	}
	return words
}
