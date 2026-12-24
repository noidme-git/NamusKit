package gate_test

import (
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// framed is an event as an EVENT frame to a client carries it: eventID by author, of kind, dated at, with a d tag of
// d when d isn't "".
func framed(eventID, author string, kind nostr.Kind, d string, at time.Time) nostr.Event {
	event := nostr.Event{ID: eventID, PubKey: author, CreatedAt: at.Unix(), Kind: kind, Tags: [][]string{}}
	if d != "" {
		event.Tags = [][]string{{"d", d}}
	}
	return event
}

func TestServeFilter(t *testing.T) {
	moderator := strings.Repeat("e", 64)
	banned, vanished, seller := strings.Repeat("3", 64), strings.Repeat("4", 64), strings.Repeat("5", 64)
	held, denied := strings.Repeat("1", 64), strings.Repeat("2", 64)
	// reads is the relay's read policy: reports (1984) to its moderators, and the rest to anyone. The serve filter
	// sends held events to the same moderators, given once.
	reads := gate.ReadPolicy{
		Rules:      []gate.ReadRule{{Kinds: kinds(1984), Who: gate.AnyModerator}, {Who: gate.Anyone}},
		Moderators: []string{moderator},
	}
	filter := gate.ServeFilter{
		List: banList(t,
			ban(bans.Key, banned, 0),
			ban(bans.Vanished, vanished, time.Hour),
			ban(bans.Address, "30402:"+seller+":bike", 0),
			ban(bans.Event, denied, 0),
			ban(bans.Held, held, 0),
		),
		Read: reads,
	}
	asModerator := gate.Session{Logins: []string{own, moderator}, Claims: relayClaims}
	later := banDay.Add(2 * time.Hour)

	tests := []struct {
		name  string
		event nostr.Event
		to    gate.Session
		want  bans.Subject // "" for an event sent
	}{
		{"a banned author's event", framed(id, banned, 1, "", banDay), loggedIn, bans.Key},
		{"a vanished author's event from before it vanished", framed(id, vanished, 1, "", banDay), loggedIn,
			bans.Vanished},
		{"a vanished author's event from after it vanished", framed(id, vanished, 1, "", later), loggedIn, ""},
		{"a version of a denied address", framed(id, seller, 30402, "bike", later), guest, bans.Address},
		{"another address of the same author", framed(id, seller, 30402, "car", later), guest, ""},
		{"a denied event", framed(denied, other, 1, "", banDay), loggedIn, bans.Event},
		{"a held event, to a guest", framed(held, other, 30402, "lamp", banDay), guest, bans.Held},
		{"a held event, to a login that isn't a moderator's", framed(held, other, 30402, "lamp", banDay), loggedIn,
			bans.Held},
		{"a held event, to a moderator", framed(held, other, 30402, "lamp", banDay), asModerator, ""},
		{"a denied event, to a moderator", framed(denied, other, 1, "", banDay), asModerator, bans.Event},
		{"a held event by a banned author, to a moderator: a ban comes before a hold",
			framed(held, banned, 1, "", banDay), asModerator, bans.Key},
		{"an event no entry names", framed(id, other, 1, "", banDay), guest, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			entry, dropped := filter.Drops(test.to, test.event, later)
			if entry.Subject != test.want || dropped != (test.want != "") {
				t.Errorf("Drops = %q, %v; want %q", entry.Subject, dropped, test.want)
			}
		})
	}

	t.Run("a held event goes to the connections that read reports, and to no other", func(t *testing.T) {
		event := framed(held, other, 30402, "lamp", banDay)
		for _, to := range []gate.Session{guest, loggedIn, asModerator} {
			_, readsReports := reads.Check(to, filters(t, `{"kinds":[1984]}`)...)
			if _, dropped := filter.Drops(to, event, later); dropped != readsReports {
				t.Errorf("logged in as %d keys: Drops = %v, while Check of reports refuses: %v", len(to.Logins),
					dropped, readsReports)
			}
		}
	})

	t.Run("a held listing is hidden until its hold is lifted, and so is a copy sent again", func(t *testing.T) {
		listing := framed(held, seller, 30402, "lamp", banDay)
		hold := ban(bans.Held, held, 0)
		lift := ban(bans.Held, held, 3*time.Hour)
		lift.Lift = true
		holding := gate.ServeFilter{List: banList(t, hold)}
		lifted := gate.ServeFilter{List: banList(t, hold, lift)}
		for _, at := range []time.Time{later, banDay.Add(4 * time.Hour)} {
			if _, dropped := holding.Drops(guest, listing, at); !dropped {
				t.Errorf("Drops at %v while it's held = false; want true", at)
			}
		}
		if entry, dropped := lifted.Drops(guest, listing, banDay.Add(4*time.Hour)); dropped {
			t.Errorf("Drops once the hold is lifted = %q, true; want false", entry.Subject)
		}
	})

	t.Run("a ban that lapsed drops nothing", func(t *testing.T) {
		lapsing := ban(bans.Key, banned, 0)
		lapsing.Until = banDay.Add(time.Hour)
		lapsed := gate.ServeFilter{List: banList(t, lapsing)}
		if entry, dropped := lapsed.Drops(guest, framed(id, banned, 1, "", banDay), later); dropped {
			t.Errorf("Drops = %q, true; want false", entry.Subject)
		}
	})

	t.Run("no list drops nothing", func(t *testing.T) {
		if entry, dropped := (gate.ServeFilter{}).Drops(guest, framed(denied, banned, 1, "", banDay), later); dropped {
			t.Errorf("Drops = %q, true; want false", entry.Subject)
		}
	})
}
