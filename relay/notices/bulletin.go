package notices

import (
	"context"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// longForm is the kind of a long-form post (NIP-23), which a bulletin is.
const longForm nostr.Kind = 30023

// Bulletin is a reminder of an operator's rules, which it publishes from time to time, as its rules or the law ask,
// for people's apps to show: a long-form post (NIP-23) from the operator's key, in the words its page gives, in the
// language or languages the page writes it in.
type Bulletin struct {
	// ID names the bulletin, as its d tag: 1 to 128 ASCII letters, digits, and - _ . or :, such as rules-2026-q4. A
	// bulletin published again under its ID, with a later Published, replaces the one before.
	ID string
	// Title is its title; empty for none.
	Title string
	// Text is what it says, in Markdown, as NIP-23 asks.
	Text string
	// Published is when it's published: its date, and its published_at.
	Published time.Time
}

// Publication is what an operator's journal records of a bulletin's publication: what was published and when, never
// its words, which the event's ID stands for. Its JSON is {"address":…,"event":…,"published":…}, always in that
// order, so the same publication is always the same bytes.
type Publication struct {
	// Address is the bulletin's address, 30023:pubkey:ID, which every version of it shares.
	Address string `json:"address"`
	// Event is the published version's ID, which its words hash to.
	Event string `json:"event"`
	// Published is when it was published, in whole seconds since 1970.
	Published int64 `json:"published"`
}

// Sign signs the bulletin with signer, the operator's key, and returns the event the caller publishes, and the
// Publication the operator's journal records once the relay has taken it. The event's tags are its d, the ID; its
// title, when it has one; and its published_at; its content is the text, and its date Published.
//
// It refuses, with an Error, no signer (ErrSigner); a bulletin whose ID isn't a name, or with no text, or a title or
// text that isn't UTF-8 (ErrBulletin); and a time an event can't give (ErrTime). A refusal from the signer is
// returned as it is.
func (b Bulletin) Sign(ctx context.Context, signer nostr.Signer) (nostr.Event, Publication, error) {
	switch {
	case signer == nil:
		return nostr.Event{}, Publication{}, ErrSigner
	case !isName(b.ID) || b.Text == "" || !utf8.ValidString(b.Text) || !utf8.ValidString(b.Title):
		return nostr.Event{}, Publication{}, ErrBulletin
	case !isEventTime(b.Published):
		return nostr.Event{}, Publication{}, ErrTime
	}
	tags := [][]string{{"d", b.ID}}
	if b.Title != "" {
		tags = append(tags, []string{"title", b.Title})
	}
	tags = append(tags, []string{"published_at", seconds(b.Published)})
	event, err := signer.Sign(ctx, nostr.Event{CreatedAt: b.Published.Unix(), Kind: longForm, Tags: tags,
		Content: b.Text})
	if err != nil {
		return nostr.Event{}, Publication{}, err
	}
	address, _ := event.Address()
	return event, Publication{Address: address.String(), Event: event.ID, Published: event.CreatedAt}, nil
}

// isName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :, so it can't carry a person's words.
func isName(text string) bool {
	if len(text) == 0 || len(text) > 128 {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}
