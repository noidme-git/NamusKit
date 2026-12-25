package access_test

import (
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// banned is a ban of value, of subject, made two hours before noon.
func banned(subject bans.Subject, value string) bans.Entry {
	return bans.Entry{Subject: subject, Value: value, Why: "spam.repeat", Ticket: "T-1", At: noon.Add(-2 * time.Hour)}
}

// lifted is the lift of a ban of value, of subject, made an hour before noon.
func lifted(subject bans.Subject, value string) bans.Entry {
	return bans.Entry{Subject: subject, Value: value, Lift: true, Why: "appeal.granted", Ticket: "T-2",
		At: noon.Add(-time.Hour)}
}

// factsBanning are facts whose ban list holds entries, in their order.
func factsBanning(t *testing.T, entries ...bans.Entry) *policytest.Facts {
	t.Helper()
	data, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatal(err)
	}
	list := bans.Parse(data)
	if problems := list.Problems(); len(problems) > 0 {
		t.Fatalf("the test's ban list: %v", problems)
	}
	return &policytest.Facts{BanList: list}
}

// A blob's hash, another's, and a device's keyed hash, as 64 lowercase hex digits; and a listing's address by alice.
var (
	photo      = strings.Repeat("e5", 32)
	otherPhoto = strings.Repeat("f6", 32)
	device     = strings.Repeat("d7", 32)
	carAddress = nostr.Address{Kind: 30402, PubKey: alice, Identifier: "car"}
)

func TestBansRefuseWhatTheBanListBans(t *testing.T) {
	const refused = "blocked: banned by the relay's moderators"
	listing := event(30402, sixteenBits, []string{"d", "car"})
	withImage := event(30402, sixteenBits, []string{"d", "bike"},
		[]string{"image", "https://blobs.example.org/" + photo + ".jpg"})
	withImeta := event(1, sixteenBits, []string{"imeta", "url https://blobs.example.org/" + photo + ".webp",
		"x " + photo, "m image/webp"})
	inAnotherTag := event(1, sixteenBits, []string{"r", "https://blobs.example.org/" + photo})
	inALongerRun := event(1, sixteenBits, []string{"image", "https://blobs.example.org/" + photo + "ab.jpg"})
	inAWord := event(1, sixteenBits, []string{"image", "https://blobs.example.org/z" + photo + ".jpg"})
	inUpperCase := event(1, sixteenBits, []string{"image", "https://blobs.example.org/" + strings.ToUpper(photo)})
	inMixedCase := event(1, sixteenBits, []string{"imeta", "x " + strings.ToUpper(photo[:32]) + photo[32:]})
	older := event(1, sixteenBits)
	older.CreatedAt = noon.Add(-3 * time.Hour).Unix()
	vanishing := event(62, sixteenBits, []string{"relay", "ALL_RELAYS"})
	tests := []struct {
		name  string
		facts []bans.Entry
		event nostr.Event
		want  string
	}{
		{"nothing banned", nil, listing, ""},
		{"a banned key", []bans.Entry{banned(bans.Key, alice)}, listing, refused + " [bans.key]"},
		{"a banned key's request to vanish, as a banned key is refused everywhere", []bans.Entry{banned(bans.Key, alice)},
			vanishing, refused + " [bans.key]"},
		{"another key's ban", []bans.Entry{banned(bans.Key, bob)}, listing, ""},
		{"a banned address", []bans.Entry{banned(bans.Address, carAddress.String())}, listing,
			refused + " [bans.address]"},
		{"another address of the key", []bans.Entry{banned(bans.Address, carAddress.String())}, withImage, ""},
		{"a banned event", []bans.Entry{banned(bans.Event, sixteenBits)}, listing, refused + " [bans.event]"},
		{"a banned photo in an image tag", []bans.Entry{banned(bans.Hash, photo)}, withImage,
			refused + " [bans.hash@image]"},
		{"a banned photo in an imeta tag", []bans.Entry{banned(bans.Hash, photo)}, withImeta,
			refused + " [bans.hash@imeta]"},
		{"another photo's ban", []bans.Entry{banned(bans.Hash, otherPhoto)}, withImage, ""},
		{"a hash in a tag the rule doesn't read", []bans.Entry{banned(bans.Hash, photo)}, inAnotherTag, ""},
		{"a hash inside a longer run of hex", []bans.Entry{banned(bans.Hash, photo)}, inALongerRun, ""},
		{"a hash inside a word", []bans.Entry{banned(bans.Hash, photo)}, inAWord, ""},
		{"a banned photo's hash in upper case", []bans.Entry{banned(bans.Hash, photo)}, inUpperCase,
			refused + " [bans.hash@image]"},
		{"a banned photo's hash in mixed case", []bans.Entry{banned(bans.Hash, photo)}, inMixedCase,
			refused + " [bans.hash@imeta]"},
		{"a vanished key's event dated before it vanished", []bans.Entry{banned(bans.Vanished, alice)}, older,
			refused + " [bans.vanished]"},
		{"a vanished key's newer event", []bans.Entry{banned(bans.Vanished, alice)}, listing, ""},
		{"a lifted ban", []bans.Entry{banned(bans.Key, alice), lifted(bans.Key, alice)}, listing, ""},
		{"a ban made again after its lift", []bans.Entry{banned(bans.Key, alice), lifted(bans.Key, alice),
			banned(bans.Key, alice)}, listing, refused + " [bans.key]"},
		{"a lifted photo", []bans.Entry{banned(bans.Hash, photo), lifted(bans.Hash, photo)}, withImage, ""},
		{"a ban that lapsed", []bans.Entry{{Subject: bans.Key, Value: alice, Why: "spam.repeat", Ticket: "T-1",
			At: noon.Add(-2 * time.Hour), Until: noon}}, listing, ""},
		{"a hold, which the hold rule answers", []bans.Entry{banned(bans.Held, sixteenBits)}, listing, ""},
		{"a network, which the plugin can't see", []bans.Entry{banned(bans.Network, "2001:db8::/32")}, listing, ""},
		{"a device, which only the gate sees", []bans.Entry{banned(bans.Device, device)}, listing, ""},
	}
	c := chainOf(t, nil, step{"bans", `{}`})
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := answer(c, input(test.event, "network:a", noon), factsBanning(t, test.facts...))
			if got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestBansShadowKeysOnlyWhenAsked(t *testing.T) {
	listing := event(30402, sixteenBits, []string{"d", "car"})
	tests := []struct {
		name    string
		options string
		ban     bans.Entry
		want    policy.Action
	}{
		{"a banned key, by default", `{}`, banned(bans.Key, alice), policy.Reject},
		{"a banned key, shadowed", `{"shadowKeys":true}`, banned(bans.Key, alice), policy.ShadowReject},
		{"a banned address, with keys shadowed", `{"shadowKeys":true}`, banned(bans.Address, carAddress.String()),
			policy.Reject},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, nil, step{"bans", test.options})
			if got := c.Decide(input(listing, "network:a", noon), factsBanning(t, test.ban)).Action; got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestBansReadTheTagsAndWordsTheProfileGives(t *testing.T) {
	const options = `{"id":"moderation","hashTags":["r"],"words":"not here"}`
	inR := event(1, sixteenBits, []string{"r", "https://blobs.example.org/" + photo})
	inImage := event(1, sixteenBits, []string{"image", "https://blobs.example.org/" + photo})
	facts := factsBanning(t, banned(bans.Hash, photo), banned(bans.Key, bob))
	c := chainOf(t, nil, step{"bans", options})
	tests := []struct {
		name string
		ev   nostr.Event
		want string
	}{
		{"a tag it reads", inR, "blocked: not here [moderation.hash@r]"},
		{"a tag it no longer reads", inImage, ""},
		{"a banned key", by(bob, inImage), "blocked: not here [moderation.key]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := answer(c, input(test.ev, "network:a", noon), facts); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestBansRefuseOptionsAtTheirPaths(t *testing.T) {
	const at = "$.rules[0].options"
	checkRefusals(t, "bans", nil, []refusalTest{
		{"a tag with no name", `{"hashTags":["image",""]}`,
			strict.Errors{{Path: at + ".hashTags[1]", Problem: access.BadTag}}},
		{"words that aren't one line", `{"words":"a\nb"}`, strict.Errors{{Path: at + ".words", Problem: profile.BadWords}}},
		{"a file of its own, which Facts reads instead", `{"file":"@bans"}`,
			strict.Errors{{Path: at + ".file", Problem: strict.UnknownKey}}},
	})
}
