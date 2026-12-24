package notices_test

import (
	"encoding/json"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/notices"
)

// reminder is a bulletin in test words.
var reminder = notices.Bulletin{ID: "rules-2026-q4", Title: "test title", Text: "test words\n\nmore test words",
	Published: at}

func TestABulletinsEventAndWhatTheJournalRecordsOfIt(t *testing.T) {
	operator := nostrtest.NewSigner("operator")
	event, published, err := reminder.Sign(t.Context(), operator)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
		t.Fatalf("the bulletin isn't an event a relay keeps: %v", err)
	}
	if event.Kind != 30023 || event.PubKey != operator.PublicKey() || event.CreatedAt != at.Unix() {
		t.Errorf("bulletin: kind %d by %s at %d; want a long-form post (30023) by the operator at %d", event.Kind,
			event.PubKey, event.CreatedAt, at.Unix())
	}
	if event.Content != reminder.Text {
		t.Errorf("content %q, want %q", event.Content, reminder.Text)
	}
	tags := [][]string{{"d", "rules-2026-q4"}, {"title", "test title"}, {"published_at", atSeconds}}
	if !slices.EqualFunc(event.Tags, tags, slices.Equal) {
		t.Errorf("tags %v\nwant %v", event.Tags, tags)
	}

	data, err := json.Marshal(published)
	if err != nil {
		t.Fatal(err)
	}
	want := `{"address":"30023:` + operator.PublicKey() + `:rules-2026-q4","event":"` + event.ID +
		`","published":` + atSeconds + `}`
	if string(data) != want {
		t.Errorf("the journal's data %s\nwant %s", data, want)
	}
	if address, isAddressable := event.Address(); !isAddressable || address.String() != published.Address {
		t.Errorf("the journal names %s, the event's address is %v", published.Address, address)
	}
}

func TestABulletinWithNoTitleLeavesItsTagOut(t *testing.T) {
	untitled := reminder
	untitled.Title = ""
	event, _, err := untitled.Sign(t.Context(), nostrtest.NewSigner("operator"))
	if err != nil {
		t.Fatal(err)
	}
	tags := [][]string{{"d", "rules-2026-q4"}, {"published_at", atSeconds}}
	if !slices.EqualFunc(event.Tags, tags, slices.Equal) {
		t.Errorf("tags %v\nwant %v", event.Tags, tags)
	}
}

func TestBulletinRefusals(t *testing.T) {
	changed := func(change func(*notices.Bulletin)) notices.Bulletin {
		bulletin := reminder
		change(&bulletin)
		return bulletin
	}
	tests := []struct {
		name     string
		bulletin notices.Bulletin
		signer   nostr.Signer
		want     error
	}{
		{"no ID", changed(func(b *notices.Bulletin) { b.ID = "" }), nostrtest.NewSigner("operator"),
			notices.ErrBulletin},
		{"an ID that isn't a name", changed(func(b *notices.Bulletin) { b.ID = "rules for q4" }),
			nostrtest.NewSigner("operator"), notices.ErrBulletin},
		{"an ID over 128 bytes", changed(func(b *notices.Bulletin) { b.ID = strings.Repeat("r", 129) }),
			nostrtest.NewSigner("operator"), notices.ErrBulletin},
		{"no text", changed(func(b *notices.Bulletin) { b.Text = "" }), nostrtest.NewSigner("operator"),
			notices.ErrBulletin},
		{"text that isn't UTF-8", changed(func(b *notices.Bulletin) { b.Text = "\xff" }),
			nostrtest.NewSigner("operator"), notices.ErrBulletin},
		{"a title that isn't UTF-8", changed(func(b *notices.Bulletin) { b.Title = "\xff" }),
			nostrtest.NewSigner("operator"), notices.ErrBulletin},
		{"no time", changed(func(b *notices.Bulletin) { b.Published = time.Time{} }),
			nostrtest.NewSigner("operator"), notices.ErrTime},
		{"no signer", reminder, nil, notices.ErrSigner},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, _, err := test.bulletin.Sign(t.Context(), test.signer); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
