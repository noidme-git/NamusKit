// Package watch reads and matches watches: the standing searches a device leaves with a matcher beside a relay, so
// it hears of new listings (package nip99) while its app is closed. A watch holds only what a filter needs: the
// geohash cells a listing must be in one of, the topics and labels it must have one of, and the kinds of event it may
// be; then the least time between two alerts, the pass the alerts are pushed with, sealed for the push relay, and
// when the watch ends. A search's words, its price ranges and the rest stay on the device: an alert says how many new
// listings matched, and the device applies its whole search to them.
//
// Parse reads a watch's body, as a device sends it, strictly and within the operator's Limits. Match tells
// whether a listing is one a watch asks for, and Place where a listing is. A Throttle paces a watch's alerts: one at
// once, then at most one each quiet period, with the count of the new listings that matched meanwhile; a Pace is
// where they stand, which carries a Throttle on when it's made again, and a Search what a watch finds and how often,
// which tells a watch put again that keeps its Pace from one that starts afresh. A Key is what a watch is kept under:
// its owner, the key that signs its requests, and its ID.
//
// No I/O, no clock and no logging: the time comes in as a value, and a refusal names a field, never what it holds.
//
// Level: atom.
package watch

import (
	"encoding/base64"
	"fmt"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Watch is a standing search, as a matcher keeps it: what a listing must be to match it, how often its device may
// be alerted, where to, and until when.
type Watch struct {
	// Cells are the geohash cells a listing must be in one of, in the device's order: each a cell, in lowercase, of a
	// length the limits take.
	Cells []string
	// Topics are the topics (t) a listing must have one of; none for any.
	Topics []string
	// LabelNamespace is the NIP-32 namespace Labels are in.
	LabelNamespace string
	// Labels are the labels (l), in LabelNamespace, a listing must have one of; none for any.
	Labels []string
	// Kinds are the kinds of event a listing may be.
	Kinds []nostr.Kind
	// QuietPeriod is the least time between two alerts, in whole seconds: the device's, or the limits'
	// MinQuietPeriod when that's longer; zero, when the limits let a device ask for it, for an alert for each listing.
	QuietPeriod time.Duration
	// Pass is where the alerts are pushed: a pass sealed for the push relay, which a matcher passes on unread.
	Pass []byte
	// Expires is when the watch ends, in whole seconds.
	Expires time.Time
}

// Limits are what a matcher's operator lets one watch hold, which Parse applies as it reads a body: a watch keeps
// what it was read with, so limits changed later reach a watch when its device puts it again, as it does before its
// end. DefaultLimits gives neutral ones.
type Limits struct {
	// Lengths are the shortest and the longest cell a watch may hold, from 1 to 12, the shorter first. A cell of
	// length 6 is about 1.2 by 0.6 km; one of length 7, about 150 m, can place a home.
	Lengths [2]int
	// MaxValues is the most cells, topics, labels or kinds a watch may hold, each list counted alone.
	MaxValues int
	// MaxWordBytes is the longest topic, label or label namespace, in bytes.
	MaxWordBytes int
	// MaxPassBytes is the longest pass, in bytes once decoded.
	MaxPassBytes int
	// MaxLifetime is the furthest ahead a watch may end.
	MaxLifetime time.Duration
	// Skew is how far ahead of the matcher's clock a device's may run when it dates the watch's end: as far as the
	// window of the request's credential lets it (package httpauth's Window.After).
	Skew time.Duration
	// MaxCounted is the most listings a watch's Throttle tells apart while an alert waits; it counts those past it
	// without telling them apart.
	MaxCounted int
	// MinQuietPeriod is the least quiet period a watch gets, in whole seconds, from zero to MaxLifetime: Parse gives a
	// watch this one in place of a shorter one its device asks for, so the watch alerts at most once each
	// MinQuietPeriod. Zero lets a device ask for an alert for each listing.
	MinQuietPeriod time.Duration
}

// DefaultLimits are neutral limits: cells of lengths 3 to 6, at most 64 values in each list, words of at most 128
// bytes, a pass of at most 1,024 bytes, an end at most 30 days ahead, a minute of skew, as NIP-98 suggests, 32
// listings told apart for an alert, and at least 15 minutes between two alerts.
func DefaultLimits() Limits {
	return Limits{
		Lengths:        [2]int{3, 6},
		MaxValues:      64,
		MaxWordBytes:   128,
		MaxPassBytes:   1024,
		MaxLifetime:    30 * 24 * time.Hour,
		Skew:           time.Minute,
		MaxCounted:     32,
		MinQuietPeriod: 15 * time.Minute,
	}
}

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrLimits is limits Check refuses. The error it comes in names what's wrong with them.
const ErrLimits Error = "watch: limits refused"

// Check refuses, with ErrLimits, lengths that aren't a cell's, from 1 to 12, the shorter first; a MaxValues,
// MaxWordBytes, MaxPassBytes or MaxCounted below 1; a MaxLifetime that isn't above zero; a Skew below zero; a
// MaxLifetime and Skew that add up past what a time.Duration holds; and a MinQuietPeriod below zero, past MaxLifetime,
// or not in whole seconds, such as a count of seconds given as nanoseconds.
func (l Limits) Check() error {
	problem := ""
	switch {
	case l.Lengths[0] < 1 || l.Lengths[0] > l.Lengths[1] || l.Lengths[1] > geohash.MaxLength:
		problem = "lengths that aren't a cell's, the shorter first"
	case l.MaxValues < 1 || l.MaxWordBytes < 1 || l.MaxPassBytes < 1 || l.MaxCounted < 1:
		problem = "a most below 1"
	case l.MaxLifetime <= 0:
		problem = "a lifetime that isn't above zero"
	case l.Skew < 0:
		problem = "a skew below zero"
	case l.MaxLifetime > math.MaxInt64-l.Skew:
		problem = "a lifetime and a skew past what a duration holds"
	case l.MinQuietPeriod < 0 || l.MinQuietPeriod > l.MaxLifetime || l.MinQuietPeriod%time.Second != 0:
		problem = "a least quiet period below zero, past the lifetime, or not in whole seconds"
	}
	if problem != "" {
		return fmt.Errorf("%w: %s", ErrLimits, problem)
	}
	return nil
}

// The problems Parse finds, beside strict's own and nostr's NoValue and OutOfRange. None repeats a value.
const (
	// BadCell is a cell that isn't a geohash cell, in lowercase, of a length the limits take.
	BadCell strict.Problem = "not a geohash cell of an accepted length"
	// Empty is a list of cells or kinds with none in it, or an empty topic, label, label namespace or pass.
	Empty strict.Problem = "empty"
	// Repeated is a value a list gives more than once.
	Repeated strict.Problem = "given more than once"
	// TooMany is a list holding more values than the limits take.
	TooMany strict.Problem = "more values than a watch takes"
	// TooLong is a topic, a label, a label namespace or a pass longer than the limits take.
	TooLong strict.Problem = "longer than a watch takes"
	// NotBase64 is a pass that isn't base64 in its standard alphabet, with its padding, on one line.
	NotBase64 strict.Problem = "not base64"
)

// body is a watch's body as strict reads it: a key the body leaves out, or gives as null, stays nil.
type body struct {
	Cells              *[]string `json:"cells"`
	Expires            *int64    `json:"expires"`
	Kinds              *[]int64  `json:"kinds"`
	LabelNamespace     *string   `json:"labelNamespace"`
	Labels             *[]string `json:"labels"`
	Pass               *string   `json:"pass"`
	QuietPeriodSeconds *int64    `json:"quietPeriodSeconds"`
	Topics             *[]string `json:"topics"`
}

// Parse reads data, a watch's body, as a device sends it at now: one JSON object with the keys cells, expires,
// kinds, labelNamespace, labels, pass, quietPeriodSeconds and topics, each exactly as it's written, none twice and
// none left out or null, as package strict reads JSON. Its values must keep to limits:
//
//   - cells: 1 to MaxValues geohash cells, in lowercase, from the shortest to the longest length the limits take,
//     none twice (Empty, TooMany, BadCell, Repeated);
//   - expires: when the watch ends, in whole seconds since 1970 began: after now, and at most MaxLifetime and Skew
//     after it (nostr.OutOfRange);
//   - kinds: 1 to MaxValues kinds of event, each from 0 to 65,535, none twice (Empty, TooMany, nostr.OutOfRange,
//     Repeated);
//   - labelNamespace: the labels' NIP-32 namespace, 1 to MaxWordBytes bytes (Empty, TooLong);
//   - labels and topics: up to MaxValues words, each 1 to MaxWordBytes bytes, none twice; none for any (TooMany,
//     Empty, TooLong, Repeated);
//   - pass: 1 to MaxPassBytes bytes, as base64 in its standard alphabet, with its padding, on one line (Empty,
//     NotBase64, TooLong);
//   - quietPeriodSeconds: the least time between two alerts, in whole seconds, from 0 to MaxLifetime
//     (nostr.OutOfRange); the watch gets MinQuietPeriod in place of a shorter one.
//
// When the body breaks a rule, the error is a strict.Errors: strict's own refusals, or else this package's and
// nostr's, in the order of their keys' names, within the bounds a strict.Collector keeps; and the Watch is the zero
// Watch. It returns Check's error for limits Check refuses.
func Parse(data []byte, now time.Time, limits Limits) (Watch, error) {
	if err := limits.Check(); err != nil {
		return Watch{}, err
	}
	var b body
	if err := strict.Decode(data, &b); err != nil {
		return Watch{}, err
	}
	c := checker{limits: limits}
	var w Watch
	if c.present("$.cells", b.Cells != nil) {
		w.Cells = checkList(&c, "$.cells", *b.Cells, true, c.cell)
	}
	if c.present("$.expires", b.Expires != nil) {
		w.Expires = c.expires(*b.Expires, now)
	}
	if c.present("$.kinds", b.Kinds != nil) {
		for _, kind := range checkList(&c, "$.kinds", *b.Kinds, true, kindProblem) {
			w.Kinds = append(w.Kinds, nostr.Kind(kind))
		}
	}
	if c.present("$.labelNamespace", b.LabelNamespace != nil) {
		if problem := c.word(*b.LabelNamespace); problem != "" {
			c.refusals.Refuse("$.labelNamespace", problem)
		}
		w.LabelNamespace = *b.LabelNamespace
	}
	if c.present("$.labels", b.Labels != nil) {
		w.Labels = checkList(&c, "$.labels", *b.Labels, false, c.word)
	}
	if c.present("$.pass", b.Pass != nil) {
		w.Pass = c.pass(*b.Pass)
	}
	if c.present("$.quietPeriodSeconds", b.QuietPeriodSeconds != nil) {
		w.QuietPeriod = c.quietPeriod(*b.QuietPeriodSeconds)
	}
	if c.present("$.topics", b.Topics != nil) {
		w.Topics = checkList(&c, "$.topics", *b.Topics, false, c.word)
	}
	if err := c.refusals.Err(); err != nil {
		return Watch{}, err
	}
	return w, nil
}

// checker checks a body's values against limits, gathering its refusals.
type checker struct {
	limits   Limits
	refusals strict.Collector
}

// present reports whether a key the body must give is there, and refuses it as nostr.NoValue when it isn't.
func (c *checker) present(path string, isPresent bool) bool {
	if !isPresent {
		c.refusals.Refuse(path, nostr.NoValue)
	}
	return isPresent
}

// checkList checks a list at path: its count, then each value with problem, and that none is given twice. It returns
// the list, or nil when it's empty or refused whole. A list a watch must hold values in is required.
func checkList[T comparable](c *checker, path string, values []T, required bool, problem func(T) strict.Problem) []T {
	switch {
	case len(values) == 0:
		if required {
			c.refusals.Refuse(path, Empty)
		}
		return nil
	case len(values) > c.limits.MaxValues:
		c.refusals.Refuse(path, TooMany)
		return nil
	}
	seen := make(map[T]bool, len(values))
	for index, value := range values {
		if c.refusals.IsFull() {
			break
		}
		at := path + "[" + strconv.Itoa(index) + "]"
		if found := problem(value); found != "" {
			c.refusals.Refuse(at, found)
		} else if seen[value] {
			c.refusals.Refuse(at, Repeated)
		}
		seen[value] = true
	}
	return values
}

// cell is what's wrong with a cell, or "" when it's one the limits take.
func (c *checker) cell(text string) strict.Problem {
	if !geohash.Valid(text) || len(text) < c.limits.Lengths[0] || len(text) > c.limits.Lengths[1] {
		return BadCell
	}
	return ""
}

// word is what's wrong with a topic, a label or a label namespace, or "" when it's one the limits take.
func (c *checker) word(text string) strict.Problem {
	switch {
	case text == "":
		return Empty
	case len(text) > c.limits.MaxWordBytes:
		return TooLong
	}
	return ""
}

// kindProblem is what's wrong with a kind, or "" when it's one NIP-01 has.
func kindProblem(kind int64) strict.Problem {
	if kind < 0 || kind > 65535 {
		return nostr.OutOfRange
	}
	return ""
}

// expires reads a watch's end, in seconds since 1970 began, which must come after now and within the lifetime and
// the skew. It compares seconds, so an end as far as an int64 goes never wraps around.
func (c *checker) expires(seconds int64, now time.Time) time.Time {
	latest := now.Add(c.limits.MaxLifetime + c.limits.Skew).Unix()
	if seconds <= now.Unix() || seconds > latest {
		c.refusals.Refuse("$.expires", nostr.OutOfRange)
		return time.Time{}
	}
	return time.Unix(seconds, 0).UTC()
}

// quietPeriod reads the least time between two alerts, in seconds, from 0 to the lifetime, and gives the limits'
// least in place of a shorter one: the device asks for no less, and gets no less than the limits let.
func (c *checker) quietPeriod(seconds int64) time.Duration {
	if seconds < 0 || seconds > int64(c.limits.MaxLifetime/time.Second) {
		c.refusals.Refuse("$.quietPeriodSeconds", nostr.OutOfRange)
		return 0
	}
	return max(time.Duration(seconds)*time.Second, c.limits.MinQuietPeriod)
}

// pass reads a pass's base64. It refuses one longer than the limits take before decoding it.
func (c *checker) pass(text string) []byte {
	encoding := base64.StdEncoding.Strict()
	switch {
	case text == "":
		c.refusals.Refuse("$.pass", Empty)
		return nil
	case len(text) > encoding.EncodedLen(c.limits.MaxPassBytes):
		c.refusals.Refuse("$.pass", TooLong)
		return nil
	}
	// The decoder skips line breaks, so they're refused here: a pass is one run of base64.
	raw, err := encoding.DecodeString(text)
	switch {
	case err != nil || strings.ContainsAny(text, "\r\n"):
		c.refusals.Refuse("$.pass", NotBase64)
		return nil
	case len(raw) > c.limits.MaxPassBytes:
		c.refusals.Refuse("$.pass", TooLong)
		return nil
	}
	return raw
}
