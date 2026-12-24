package access

import (
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// PowOptions are the pow rule's options, as a profile gives them:
//
//	{"floors": [
//	  {"kinds": [1, 30402], "minBits": 8, "committed": true},
//	  {"kinds": [30402], "minBits": 16, "committed": true, "youngerThan": "7d"}
//	]}
//
// asks 8 bits of every key's kind 1 and 30402 events, and 16 of a kind 30402 event by a key the relay first saw less
// than seven days before, or never.
type PowOptions struct {
	// ID names the rule in its chain; "pow" when it's empty.
	ID string `json:"id"`
	// Floors are the work events need. An event meets every floor that applies to it: each that lists its kind and,
	// when the floor has an age, whose age its author is younger than.
	Floors []PowFloor `json:"floors"`
	// Words are the refusal's words, "{bits}" in them standing for the bits the event needs: the highest floor that
	// applies to it. Empty for "proof of work below {bits} bits".
	Words string `json:"words"`
}

// PowFloor is the work events of some kinds need, as NIP-13 counts it: the leading zero bits of the event's ID.
type PowFloor struct {
	// Kinds are the kinds the floor applies to.
	Kinds []nostr.Kind `json:"kinds"`
	// MinBits is the least work it takes, from 1 to 256 bits.
	MinBits int `json:"minBits"`
	// Committed counts no more work than the target the event's nonce tag commits, so a hash luckier than its author
	// mined for counts as the target, and an event that commits none counts as none, as NIP-13 advises.
	Committed bool `json:"committed"`
	// YoungerThan, when it's given, applies the floor only to an event whose author the relay first saw less than
	// this long before it decides, or never, as package policy's Facts.FirstSeen says. Without it the floor applies
	// to every author. A gift wrap's author is a key made for it, which the relay never saw, so a floor with an age
	// asks its work of every gift wrap of its kinds.
	YoungerThan *config.Duration `json:"youngerThan"`
}

// defaultPowWords are a pow refusal's words when its options give none.
const defaultPowWords = "proof of work below {bits} bits"

// bitsPlaceholder stands for the bits an event needs, in a pow refusal's words.
const bitsPlaceholder = "{bits}"

// mostBits is the most leading zero bits an ID has.
const mostBits = 256

// pow is the rule that takes an event only with the work its floors ask. It refuses, with the code pow and the rule
// its ID, an event that falls short of a floor that applies to it, asking the highest floor that applies, so its
// author mines once to meet them all.
type pow struct {
	id     string
	floors []floor
	words  string
}

// floor is one of a pow rule's floors, as it checks it.
type floor struct {
	kinds       []nostr.Kind
	bits        int
	committed   bool
	youngerThan time.Duration // zero for every author
}

// newPow makes a pow rule from its options, refusing at its path each that is wrong.
func newPow(o *profile.Options) policy.Rule {
	var options PowOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Floors) == 0 {
		o.Refuse("$.floors", NoFloors)
	}
	r := &pow{id: or(options.ID, "pow"), words: or(options.Words, defaultPowWords)}
	for index, given := range options.Floors {
		at := "$.floors[" + strconv.Itoa(index) + "]"
		if len(given.Kinds) == 0 {
			o.Refuse(at+".kinds", NoKinds)
		}
		if given.MinBits < 1 || given.MinBits > mostBits {
			o.Refuse(at+".minBits", BadBits)
		}
		made := floor{kinds: slices.Clone(given.Kinds), bits: given.MinBits, committed: given.Committed}
		if given.YoungerThan != nil {
			if made.youngerThan = time.Duration(*given.YoungerThan); made.youngerThan <= 0 {
				o.Refuse(at+".youngerThan", BadAge)
			}
		}
		r.floors = append(r.floors, made)
	}
	if options.Words != "" {
		o.Words("$.words", r.wordsFor(mostBits))
	}
	return r
}

// ID names the rule in its chain.
func (r *pow) ID() string {
	return r.id
}

// Check refuses an event that falls short of a floor that applies to it, and has no opinion on any other event.
func (r *pow) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	ev := in.Event
	var work proof
	measured := false
	asked, short := 0, false
	for _, each := range r.floors {
		if !slices.Contains(each.kinds, ev.Kind) ||
			each.youngerThan > 0 && !isYounger(f, ev.PubKey, in.Now, each.youngerThan) {
			continue
		}
		if !measured {
			work, measured = measure(ev), true
		}
		asked = max(asked, each.bits)
		short = short || work.credit(each.committed) < each.bits
	}
	if !short {
		return policy.Verdict{}, false
	}
	return policy.Verdict{Action: policy.Reject,
		Reason: nostr.Reason{Code: nostr.CodeProofOfWork, Words: r.wordsFor(asked), Rule: r.id}}, true
}

// wordsFor are the refusal's words for an event that needs bits.
func (r *pow) wordsFor(bits int) string {
	return strings.ReplaceAll(r.words, bitsPlaceholder, strconv.Itoa(bits))
}

// isYounger reports whether the relay first saw key less than age before now, or never.
func isYounger(f policy.Facts, key string, now time.Time, age time.Duration) bool {
	seen, wasSeen := f.FirstSeen(key)
	return !wasSeen || now.Sub(seen) < age
}

// proof is an event's work, as NIP-13 counts it.
type proof struct {
	bits      int // the leading zero bits of its ID
	committed int // the bits it counts as against a floor that asks a commitment
}

// measure reads an event's work.
func measure(ev nostr.Event) proof {
	work := proof{bits: ev.Difficulty()}
	if target, commits := ev.CommittedTarget(); commits {
		work.committed = min(work.bits, target)
	}
	return work
}

// credit is the work a floor counts: no more than the committed target when it asks a commitment.
func (p proof) credit(committed bool) int {
	if committed {
		return p.committed
	}
	return p.bits
}

// or is text, or fallback when it's empty.
func or(text, fallback string) string {
	if text == "" {
		return fallback
	}
	return text
}
