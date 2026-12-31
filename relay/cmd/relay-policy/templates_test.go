package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// privateMailboxTemplate is the profile the kit gives for a relay that keeps private messages, beside the plugin that
// reads it.
const privateMailboxTemplate = "../../templates/policy/private-mailbox.json"

// mailboxFlags are the flags that run the plugin with the private mailbox's template and a new state folder.
func mailboxFlags(t *testing.T) []string {
	t.Helper()
	return []string{"--profile", privateMailboxTemplate, "--state", t.TempDir()}
}

// expiration is an expiration tag (NIP-40) at at.
func expiration(at time.Time) []string {
	return []string{"expiration", strconv.FormatInt(at.Unix(), 10)}
}

// TestThePrivateMailboxTemplate: the template for a relay that keeps private messages takes gift wraps (kind 1059)
// with one recipient's key in a p tag, dated up to three days back, as NIP-59 dates them, and fifteen minutes ahead,
// with at most eight tags; ephemeral gift wraps (kind 21059) with that tag and at most an expiration within five
// minutes, nothing else, each tag with one value, 4 KiB of content and dated within a minute either way; DM relay lists
// (kind 10050) of up to twenty tags and 4 KiB; and deletions (kind 5) that name an event, by address only their
// author's own, with 1 KiB of reason. It asks no proof of work and reads no content, and it gives each refusal's rule,
// in the rules' own neutral words. Its rate, last, is TestABurstOverTheMailboxsBucketIsRateLimited's.
func TestThePrivateMailboxTemplate(t *testing.T) {
	now := clockAt(10, 0, 0)
	bob := nostrtest.NewSigner("bob").PublicKey()
	to := []string{"p", bob}
	wrap := func(made time.Time, content string, tags ...[]string) nostr.Event {
		return signedEvent(t, "wrap", 1059, made, tags, content)
	}
	ephemeral := func(made time.Time, content string, tags ...[]string) nostr.Event {
		return signedEvent(t, "ephemeral", 21059, made, tags, content)
	}
	of := func(seed string, kind nostr.Kind, content string, tags ...[]string) nostr.Event {
		return signedEvent(t, seed, kind, now, tags, content)
	}
	relays := make([][]string, 21)
	for index := range relays {
		relays[index] = []string{"relay", "wss://relay" + strconv.Itoa(index) + ".example.org"}
	}
	alice := nostrtest.NewSigner("alice").PublicKey()
	cases := []struct {
		name  string
		event nostr.Event
		msg   string // the refusal's; "" for an acceptance
	}{
		{"a gift wrap", wrap(now, "sealed", to), ""},
		{"one dated three days back, as NIP-59 dates them", wrap(now.Add(-72*time.Hour), "sealed", to), ""},
		{"one dated a second before that", wrap(now.Add(-72*time.Hour-time.Second), "sealed", to),
			"invalid: dated too far in the past [dates.past]"},
		{"one dated fifteen minutes ahead", wrap(now.Add(15*time.Minute), "sealed", to), ""},
		{"one dated a second after that", wrap(now.Add(15*time.Minute+time.Second), "sealed", to),
			"invalid: dated too far in the future [dates.ahead]"},
		{"one with no recipient", wrap(now, "sealed"), "invalid: a required tag is missing [tags.missing@p]"},
		{"one with two", wrap(now, "sealed", to, []string{"p", alice}),
			"invalid: a tag is given too many times [tags.too-many@p]"},
		{"one whose recipient isn't a key in lowercase hex", wrap(now, "sealed", []string{"p", strings.ToUpper(bob)}),
			"invalid: a tag's value is malformed [tags.malformed@p]"},
		{"one with a relay hint after its recipient", wrap(now, "sealed", []string{"p", bob, "wss://relay.example.org"}),
			""},
		{"one with eight tags", wrap(now, "sealed", to, []string{"t", "1"}, []string{"t", "2"}, []string{"t", "3"},
			[]string{"t", "4"}, []string{"t", "5"}, []string{"t", "6"}, []string{"t", "7"}), ""},
		{"one with nine", wrap(now, "sealed", to, []string{"t", "1"}, []string{"t", "2"}, []string{"t", "3"},
			[]string{"t", "4"}, []string{"t", "5"}, []string{"t", "6"}, []string{"t", "7"}, []string{"t", "8"}),
			"invalid: too many tags [size.tags]"},
		{"one with words a content rule would read, and no proof of work", wrap(now,
			"call 98765 43210 or see example.org", to), ""},

		{"an ephemeral gift wrap", ephemeral(now, "sealed", to), ""},
		{"one that expires in half a minute", ephemeral(now, "sealed", to, expiration(now.Add(30*time.Second))), ""},
		{"one that expires in five minutes", ephemeral(now, "sealed", to, expiration(now.Add(5*time.Minute))), ""},
		{"one that expires a second after that", ephemeral(now, "sealed", to,
			expiration(now.Add(5*time.Minute+time.Second))), "invalid: expires too far ahead [expiry.ahead@expiration]"},
		{"one that has expired", ephemeral(now, "sealed", to, expiration(now)),
			"invalid: already expired [expiry.past@expiration]"},
		{"one whose expiration isn't a date", ephemeral(now, "sealed", to, []string{"expiration", "soon"}),
			"invalid: the expiration isn't one date [expiry.malformed@expiration]"},
		{"one dated a minute back", ephemeral(now.Add(-time.Minute), "sealed", to), ""},
		{"one dated a second before that", ephemeral(now.Add(-time.Minute-time.Second), "sealed", to),
			"invalid: dated too far in the past [dates.past]"},
		{"one dated a minute ahead", ephemeral(now.Add(time.Minute), "sealed", to), ""},
		{"one dated a second after that", ephemeral(now.Add(time.Minute+time.Second), "sealed", to),
			"invalid: dated too far in the future [dates.ahead]"},
		{"one with no recipient", ephemeral(now, "sealed"), "invalid: a required tag is missing [tags.missing@p]"},
		{"one with a tag of another name", ephemeral(now, "sealed", to, []string{"e", bob}),
			"invalid: a tag this kind doesn't take [tags.other]"},
		{"one with a relay hint after its recipient", ephemeral(now, "sealed", []string{"p", bob, "wss://r.example.org"}),
			"invalid: a tag has too many values [size.tag-values@p]"},
		{"one of 4 KiB", ephemeral(now, strings.Repeat("s", 4096), to), ""},
		{"one of a byte more", ephemeral(now, strings.Repeat("s", 4097), to),
			"invalid: content too large [size.content@content]"},

		{"a DM relay list of twenty relays", of("alice", 10050, "", relays[:20]...), ""},
		{"one of twenty-one", of("alice", 10050, "", relays...), "invalid: too many tags [size.tags]"},
		{"one of 4 KiB and a byte", of("alice", 10050, strings.Repeat("r", 4097)),
			"invalid: content too large [size.content@content]"},

		{"a deletion of an event", of("alice", 5, "sent by mistake", []string{"e", strings.Repeat("ab", 32)}), ""},
		{"one of the author's own address", of("alice", 5, "", []string{"a", "10050:" + alice + ":"}), ""},
		{"one of another key's address", of("alice", 5, "", []string{"a", "10050:" + bob + ":"}),
			"invalid: a deletion names an address that isn't its author's [deletion.foreign@a]"},
		{"one that names nothing", of("alice", 5, "nothing"), "invalid: a deletion needs an e or a tag [deletion.empty]"},
		{"one with a reason of 1 KiB and a byte", of("alice", 5, strings.Repeat("r", 1025),
			[]string{"e", strings.Repeat("ab", 32)}), "invalid: content too large [size.content@content]"},

		{"a kind the mailbox doesn't keep", of("alice", 1, "hello"),
			"blocked: kind 1 is not accepted by this relay [kinds]"},
	}
	p := startPolicy(t, mailboxFlags(t)...)
	for _, each := range cases {
		want := accepted(each.event)
		if each.msg != "" {
			want = refused(each.event, each.msg)
		}
		talk(t, p, []exchange{{each.name, newRequest(t, each.event, now, homeAddress), want}})
	}
	endQuietly(t, p)
}

// TestABurstOverTheMailboxsBucketIsRateLimited: under the private mailbox's template, the clients on one network may
// write 60 events at once, then 3 a second. The rate runs after every other rule, so events an earlier rule refuses,
// however many, spend none of a network's tokens. The refusal past the bucket is rate-limited, and gives its rule and
// how long to wait before trying again only when the profile gives rule references, as the template does.
func TestABurstOverTheMailboxsBucketIsRateLimited(t *testing.T) {
	template, err := os.ReadFile(privateMailboxTemplate)
	if err != nil {
		t.Fatal(err)
	}
	const ruleRefsOn = `"ruleRefs": true`
	if strings.Count(string(template), ruleRefsOn) != 1 {
		t.Fatalf("the template gives %s other than once", ruleRefsOn)
	}
	withoutRuleRefs := testkit.TempDir(t, map[string]string{
		"profile.json": strings.Replace(string(template), ruleRefsOn, `"ruleRefs": false`, 1),
	})
	bob := nostrtest.NewSigner("bob").PublicKey()
	wraps := func(name string, count int, made time.Time, tags ...[]string) []nostr.Event {
		events := make([]nostr.Event, count)
		for index := range events {
			events[index] = signedEvent(t, "wrap", 1059, made, tags, name+" "+strconv.Itoa(index))
		}
		return events
	}
	unaddressed := wraps("unaddressed", 70, clockAt(10, 0, 0))
	burst := wraps("sealed", 61, clockAt(10, 0, 0), []string{"p", bob})
	next := wraps("next", 4, clockAt(10, 0, 0), []string{"p", bob})
	fromAnotherNetwork := wraps("elsewhere", 1, clockAt(10, 0, 0), []string{"p", bob})[0]
	for _, each := range []struct {
		name    string
		profile string
		limited string // the refusal past the bucket
	}{
		{"the template, which gives rule references", privateMailboxTemplate,
			"rate-limited: too many events, try again later [rate.network retry=1]"},
		{"the template without them", filepath.Join(withoutRuleRefs, "profile.json"),
			"rate-limited: too many events, try again later"},
	} {
		t.Run(each.name, func(t *testing.T) {
			p := startPolicy(t, "--profile", each.profile, "--state", t.TempDir())
			var exchanges []exchange
			missing := "invalid: a required tag is missing [tags.missing@p]"
			if each.profile != privateMailboxTemplate {
				missing = "invalid: a required tag is missing"
			}
			for index, event := range unaddressed {
				exchanges = append(exchanges, exchange{"refused gift wrap " + strconv.Itoa(index),
					newRequest(t, event, clockAt(10, 0, 0), homeAddress), refused(event, missing)})
			}
			for index, event := range burst[:60] {
				exchanges = append(exchanges, exchange{"gift wrap " + strconv.Itoa(index) + " of the burst",
					newRequest(t, event, clockAt(10, 0, 0), neighbourAddress), accepted(event)})
			}
			exchanges = append(exchanges,
				exchange{"the 61st", newRequest(t, burst[60], clockAt(10, 0, 0), homeAddress),
					refused(burst[60], each.limited)},
				exchange{"one from another network at once", newRequest(t, fromAnotherNetwork, clockAt(10, 0, 0),
					otherAddress), accepted(fromAnotherNetwork)})
			for index, event := range next[:3] {
				exchanges = append(exchanges, exchange{"gift wrap " + strconv.Itoa(index) + " a second on",
					newRequest(t, event, clockAt(10, 0, 1), homeAddress), accepted(event)})
			}
			exchanges = append(exchanges, exchange{"the fourth a second on", newRequest(t, next[3], clockAt(10, 0, 1),
				homeAddress), refused(next[3], each.limited)})
			talk(t, p, exchanges)
			endQuietly(t, p)
		})
	}
}
