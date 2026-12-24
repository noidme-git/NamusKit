package shape

import (
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// DatesOptions are the dates rule's options, as a profile gives them:
//
//	{"windows": [
//	  {"kinds": [1059, 10050, 5], "past": "3d", "ahead": "15m"},
//	  {"kinds": [21059], "past": "60s", "ahead": "60s"}
//	]}
//
// takes events of the first three kinds dated from three days before the relay decides to fifteen minutes after it,
// and events of kind 21059 dated within a minute of it either way.
type DatesOptions struct {
	// ID names the rule in its chain; "dates" when it's empty. A refusal's rule is "<id>.past" for an event dated
	// too long ago, which tells a client to make the event again with a new date rather than give up, and
	// "<id>.ahead" for one dated too far ahead.
	ID string `json:"id"`
	// Windows are the dates the events of each kind may give, one window to a kind.
	Windows []DatesWindow `json:"windows"`
}

// DatesWindow is when the events of some kinds may say they were made, around the time the relay decides: from Past
// before it to Ahead after it, both included, in whole seconds of that time, as an event's date gives them.
type DatesWindow struct {
	// Kinds are the kinds the window applies to.
	Kinds []nostr.Kind `json:"kinds"`
	// Past is how long before the time the relay decides an event may be dated, as "3d".
	Past *config.Duration `json:"past"`
	// Ahead is how long after it an event may be dated, as "15m".
	Ahead *config.Duration `json:"ahead"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words DatesWords `json:"words"`
}

// DatesWords are a dates window's refusals' words.
type DatesWords struct {
	// Past refuses an event dated before the window: "dated too far in the past" when it's empty.
	Past string `json:"past"`
	// Ahead refuses an event dated after it: "dated too far in the future" when it's empty.
	Ahead string `json:"ahead"`
}

// The words a dates refusal gives when its window's options give none.
const (
	defaultPastWords  = "dated too far in the past"
	defaultAheadWords = "dated too far in the future"
)

// dates is the rule that takes an event only when its date, its created_at, is within its kind's window. It refuses
// one dated before the window as invalid, with the rule "<id>.past", and one dated after it with "<id>.ahead".
type dates struct {
	id      string
	windows byKind[*window]
}

// window is one of a dates rule's windows, as it checks it.
type window struct {
	past, ahead int64 // in seconds
	words       DatesWords
}

// newDates makes a dates rule from its options, refusing at its path each that is wrong.
func newDates(o *profile.Options) policy.Rule {
	var options DatesOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Windows) == 0 {
		o.Refuse("$.windows", NoWindows)
	}
	r := &dates{id: or(options.ID, "dates"), windows: byKind[*window]{}}
	for index, given := range options.Windows {
		at := "$.windows[" + strconv.Itoa(index) + "]"
		w := &window{}
		r.windows.list(o, at+".kinds", given.Kinds, w)
		w.past = seconds(o, at+".past", given.Past)
		w.ahead = seconds(o, at+".ahead", given.Ahead)
		w.words = DatesWords{
			Past:  wordsOr(o, at+".words.past", given.Words.Past, defaultPastWords),
			Ahead: wordsOr(o, at+".words.ahead", given.Words.Ahead, defaultAheadWords),
		}
	}
	return r
}

// seconds is a duration a window needs, at path under the rule's options, in whole seconds. It refuses one the
// options leave out with NoDuration.
func seconds(o *profile.Options, path string, d *config.Duration) int64 {
	if d == nil {
		o.Refuse(path, NoDuration)
		return 0
	}
	return int64(time.Duration(*d) / time.Second)
}

// ID names the rule in its chain.
func (r *dates) ID() string {
	return r.id
}

// Check refuses an event of a kind a window lists that is dated outside the window, around in.Now's whole second,
// and has no opinion on any other event.
func (r *dates) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	w, reads := r.windows[in.Event.Kind]
	if !reads {
		return policy.Verdict{}, false
	}
	now := in.Now.Unix()
	switch date := in.Event.CreatedAt; {
	case date < now-w.past:
		return refusal(nostr.CodeInvalid, w.words.Past, r.id+".past", "")
	case date > now+w.ahead:
		return refusal(nostr.CodeInvalid, w.words.Ahead, r.id+".ahead", "")
	}
	return policy.Verdict{}, false
}
