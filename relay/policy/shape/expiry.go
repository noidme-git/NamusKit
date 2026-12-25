package shape

import (
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// ExpiryOptions are the expiry rule's options, as a profile gives them:
//
//	{"windows": [
//	  {"kinds": [30402], "required": true, "min": "1d", "max": "30d"},
//	  {"kinds": [21059], "max": "5m"}
//	]}
//
// takes a listing only with an expiration from more than a day to thirty days after the relay decides, and a
// signal of kind 21059 with none or one within five minutes.
type ExpiryOptions struct {
	// ID names the rule in its chain; "expiry" when it's empty.
	ID string `json:"id"`
	// Windows are when the events of each kind may expire, one window to a kind.
	Windows []ExpiryWindow `json:"windows"`
}

// ExpiryWindow is when the events of some kinds may expire (NIP-40), after the time the relay decides: later than
// Min after it, and no later than Max, in whole seconds of that time. A new version of an event, such as a renewal,
// is measured from when it comes. An event that gives an expiration gives one, as a date in decimal, and never one
// that has passed, which a relay would drop at once.
type ExpiryWindow struct {
	// Kinds are the kinds the window applies to.
	Kinds []nostr.Kind `json:"kinds"`
	// Required asks every event of the kinds for an expiration.
	Required bool `json:"required"`
	// Min is how long after the time the relay decides an expiration must be later than, as "1d"; when it's left
	// out, any time after it.
	Min config.Duration `json:"min"`
	// Max is how long after it an expiration may be at the latest, as "30d", which is after Min; any time when it's
	// left out.
	Max *config.Duration `json:"max"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words ExpiryWords `json:"words"`
}

// ExpiryWords are an expiry window's refusals' words.
type ExpiryWords struct {
	// Missing refuses an event without the expiration its window requires: "an expiration is required" when it's
	// empty.
	Missing string `json:"missing"`
	// Malformed refuses an event with more than one expiration, or one that isn't a date: "the expiration isn't one
	// date" when it's empty.
	Malformed string `json:"malformed"`
	// Past refuses an expiration at or before the time the relay decides: "already expired" when it's empty.
	Past string `json:"past"`
	// Soon refuses one no later than Min after it: "expires too soon" when it's empty.
	Soon string `json:"soon"`
	// Ahead refuses one later than Max after it: "expires too far ahead" when it's empty.
	Ahead string `json:"ahead"`
}

// The words an expiry refusal gives when its window's options give none.
const (
	defaultExpiryMissingWords   = "an expiration is required"
	defaultExpiryMalformedWords = "the expiration isn't one date"
	defaultExpiryPastWords      = "already expired"
	defaultExpirySoonWords      = "expires too soon"
	defaultExpiryAheadWords     = "expires too far ahead"
)

// expiryField is what an expiry refusal is about: the expiration tag.
const expiryField = "expiration"

// expiry is the rule that takes an event only with an expiration in its kind's window, read as nostr.Event's
// Expiration reads NIP-40's tag. It refuses as invalid, about the field "expiration": with "<id>.malformed" an event
// with more than one expiration or one that isn't a date; with "<id>.missing" one without the expiration its window
// requires; with "<id>.past" one that has expired, at or before the time the relay decides; with "<id>.soon" one that
// expires no later than its window's min after it; and with "<id>.ahead" one that expires later than its max.
type expiry struct {
	id      string
	windows byKind[*lifetime]
}

// lifetime is one of an expiry rule's windows, as it checks it.
type lifetime struct {
	required bool
	min, max int64 // in seconds; max is unlimited when the window leaves it out
	words    ExpiryWords
}

// newExpiry makes an expiry rule from its options, refusing at its path each that is wrong.
func newExpiry(o *profile.Options) policy.Rule {
	var options ExpiryOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Windows) == 0 {
		o.Refuse("$.windows", NoWindows)
	}
	r := &expiry{id: or(options.ID, "expiry"), windows: byKind[*lifetime]{}}
	for index, given := range options.Windows {
		at := "$.windows[" + strconv.Itoa(index) + "]"
		l := &lifetime{required: given.Required, min: int64(time.Duration(given.Min) / time.Second), max: unlimited}
		r.windows.list(o, at+".kinds", given.Kinds, l)
		if given.Max != nil {
			if l.max = int64(time.Duration(*given.Max) / time.Second); l.max <= l.min {
				o.Refuse(at+".max", BadWindow)
			}
		}
		l.words = ExpiryWords{
			Missing:   wordsOr(o, at+".words.missing", given.Words.Missing, defaultExpiryMissingWords),
			Malformed: wordsOr(o, at+".words.malformed", given.Words.Malformed, defaultExpiryMalformedWords),
			Past:      wordsOr(o, at+".words.past", given.Words.Past, defaultExpiryPastWords),
			Soon:      wordsOr(o, at+".words.soon", given.Words.Soon, defaultExpirySoonWords),
			Ahead:     wordsOr(o, at+".words.ahead", given.Words.Ahead, defaultExpiryAheadWords),
		}
	}
	return r
}

// ID names the rule in its chain.
func (r *expiry) ID() string {
	return r.id
}

// Check refuses an event of a kind a window lists whose expiration breaks the window, around in.Now's whole second,
// and has no opinion on any other event.
func (r *expiry) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	l, reads := r.windows[in.Event.Kind]
	if !reads {
		return policy.Verdict{}, false
	}
	date, has, err := in.Event.Expiration()
	switch {
	case err != nil:
		return refusal(nostr.CodeInvalid, l.words.Malformed, r.id+".malformed", expiryField)
	case !has && l.required:
		return refusal(nostr.CodeInvalid, l.words.Missing, r.id+".missing", expiryField)
	case !has:
		return policy.Verdict{}, false
	}
	now := in.Now.Unix()
	switch {
	case date <= now:
		return refusal(nostr.CodeInvalid, l.words.Past, r.id+".past", expiryField)
	case date <= now+l.min:
		return refusal(nostr.CodeInvalid, l.words.Soon, r.id+".soon", expiryField)
	case l.max != unlimited && date > now+l.max:
		return refusal(nostr.CodeInvalid, l.words.Ahead, r.id+".ahead", expiryField)
	}
	return policy.Verdict{}, false
}
