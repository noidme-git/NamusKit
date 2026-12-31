package watch_test

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// bodyKeys are a watch body's keys, as Parse's doc gives them.
var bodyKeys = []string{"cells", "expires", "kinds", "labelNamespace", "labels", "pass", "quietPeriodSeconds", "topics"}

// newCell is a geohash cell in lowercase, of geohash's alphabet, which leaves out a, i, l and o.
func newCell() *regexp.Regexp {
	return regexp.MustCompile(`^[0-9b-hjkmnp-z]+$`)
}

// readBody reads a body's keys with encoding/json, giving each key's value; ok is false unless the body is one JSON
// object, with no key twice anywhere, that gives each of the eight keys exactly, none null, and no other.
func readBody(data []byte) (fields map[string]json.RawMessage, ok bool) {
	if read := testkit.ReadJSON(data); !read.IsOneValue || read.HasDuplicateKey ||
		json.Unmarshal(data, &fields) != nil || len(fields) != len(bodyKeys) {
		return nil, false
	}
	for _, key := range bodyKeys {
		if value, found := fields[key]; !found || bytes.Equal(bytes.TrimSpace(value), []byte("null")) {
			return nil, false
		}
	}
	return fields, true
}

// unique reports whether values holds none twice.
func unique[T comparable](values []T) bool {
	seen := map[T]bool{}
	for _, value := range values {
		if seen[value] {
			return false
		}
		seen[value] = true
	}
	return true
}

// words reads a list of topics or labels as the doc gives one: up to MaxValues words, each 1 to MaxWordBytes bytes,
// none twice; nil for none.
func words(value json.RawMessage, limits watch.Limits) ([]string, bool) {
	var list []string
	if json.Unmarshal(value, &list) != nil || len(list) > limits.MaxValues || !unique(list) ||
		slices.ContainsFunc(list, func(word string) bool { return word == "" || len(word) > limits.MaxWordBytes }) {
		return nil, false
	}
	if len(list) == 0 {
		return nil, true
	}
	return list, true
}

// watchByTheDoc reads a body as Parse's doc gives one, apart from the code, at now within limits: the watch it gives,
// and whether the doc takes it.
func watchByTheDoc(cell *regexp.Regexp, data []byte, now time.Time, limits watch.Limits) (watch.Watch, bool) {
	fields, ok := readBody(data)
	if !ok {
		return watch.Watch{}, false
	}
	var w watch.Watch
	var expires, quiet int64
	var kinds []int64
	var pass string
	isBadCell := func(text string) bool {
		return !cell.MatchString(text) || len(text) < limits.Lengths[0] || len(text) > limits.Lengths[1]
	}
	if json.Unmarshal(fields["cells"], &w.Cells) != nil || len(w.Cells) < 1 || len(w.Cells) > limits.MaxValues ||
		!unique(w.Cells) || slices.ContainsFunc(w.Cells, isBadCell) {
		return watch.Watch{}, false
	}
	if json.Unmarshal(fields["expires"], &expires) != nil || expires <= now.Unix() ||
		expires > now.Add(limits.MaxLifetime+limits.Skew).Unix() {
		return watch.Watch{}, false
	}
	w.Expires = time.Unix(expires, 0).UTC()
	if json.Unmarshal(fields["kinds"], &kinds) != nil || len(kinds) < 1 || len(kinds) > limits.MaxValues ||
		!unique(kinds) || slices.ContainsFunc(kinds, func(kind int64) bool { return kind < 0 || kind > 65535 }) {
		return watch.Watch{}, false
	}
	for _, kind := range kinds {
		w.Kinds = append(w.Kinds, nostr.Kind(kind))
	}
	if json.Unmarshal(fields["labelNamespace"], &w.LabelNamespace) != nil || w.LabelNamespace == "" ||
		len(w.LabelNamespace) > limits.MaxWordBytes {
		return watch.Watch{}, false
	}
	var labelsOK, topicsOK bool
	w.Labels, labelsOK = words(fields["labels"], limits)
	w.Topics, topicsOK = words(fields["topics"], limits)
	if !labelsOK || !topicsOK {
		return watch.Watch{}, false
	}
	if json.Unmarshal(fields["pass"], &pass) != nil {
		return watch.Watch{}, false
	}
	raw, err := base64.StdEncoding.DecodeString(pass)
	if err != nil || pass == "" || base64.StdEncoding.EncodeToString(raw) != pass || len(raw) > limits.MaxPassBytes {
		return watch.Watch{}, false
	}
	w.Pass = raw
	if json.Unmarshal(fields["quietPeriodSeconds"], &quiet) != nil || quiet < 0 ||
		quiet > int64(limits.MaxLifetime/time.Second) {
		return watch.Watch{}, false
	}
	w.QuietPeriod = max(time.Duration(quiet)*time.Second, limits.MinQuietPeriod)
	return w, true
}

// watchProblems are the problems Parse finds itself, beside strict's own: this package's and nostr's.
var watchProblems = []strict.Problem{watch.BadCell, watch.Empty, watch.Repeated, watch.TooMany, watch.TooLong,
	watch.NotBase64, nostr.NoValue, nostr.OutOfRange}

// newFieldPath is the path of one of a body's fields, or of one value of its list: what a refusal of Parse's own
// names, never what the field holds.
func newFieldPath() *regexp.Regexp {
	return regexp.MustCompile(`^\$\.(` + strings.Join(bodyKeys, "|") + `)(?:\[([0-9]+)\])?$`)
}

// FuzzParse reads any body as a device's watch and holds Parse to its doc, apart from the code (watchByTheDoc): it
// takes a body the doc takes, as the watch the doc reads in it, and refuses any other, with the zero Watch and
// refusals within strict's bounds (checkWatchRefusal). Its seeds hold every body the unit tables read.
func FuzzParse(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	limits, cell, fieldPath := watch.DefaultLimits(), newCell(), newFieldPath()
	f.Fuzz(func(t *testing.T, body []byte) {
		got, err := watch.Parse(body, now, limits)
		want, takes := watchByTheDoc(cell, body, now, limits)
		switch {
		case err != nil:
			checkWatchRefusal(t, fieldPath, err)
			if !reflect.DeepEqual(got, watch.Watch{}) {
				t.Errorf("Parse gave %+v with its refusal; want the zero Watch", got)
			}
			// encoding/json reads text that isn't UTF-8 as U+FFFD, where strict may refuse it.
			if takes && utf8.Valid(body) {
				t.Errorf("Parse refused a body the doc takes: %v", err)
			}
		case !takes:
			t.Errorf("Parse took a body the doc refuses: %+v", got)
		case !reflect.DeepEqual(got, want):
			t.Errorf("Parse = %+v; the doc reads %+v", got, want)
		}
	})
}

// checkWatchRefusal holds a refusal of Parse's to its doc: within strict's bounds (testkit.CheckRefusal), and either
// strict's own, or else Parse's own alone, each at the path of one of the body's fields or of a value of its list,
// never what it holds, in the order of the keys' names and of the values in a list.
func checkWatchRefusal(t *testing.T, fieldPath *regexp.Regexp, err error) {
	t.Helper()
	testkit.CheckRefusal(t, err)
	refusals, _ := errors.AsType[strict.Errors](err)
	if !slices.ContainsFunc(refusals, func(r strict.Error) bool { return slices.Contains(watchProblems, r.Problem) }) {
		return
	}
	lastKey, lastIndex := -1, -1
	for _, refusal := range refusals {
		match := fieldPath.FindStringSubmatch(refusal.Path)
		switch {
		case refusal.Problem == strict.TooManyRefusals:
			continue
		case match == nil || !slices.Contains(watchProblems, refusal.Problem):
			t.Errorf("a refusal %v beside Parse's own, which name a field alone", refusal)
			continue
		}
		key, index := slices.Index(bodyKeys, match[1]), -1
		if match[2] != "" {
			index, _ = strconv.Atoi(match[2])
		}
		if key < lastKey || key == lastKey && index <= lastIndex {
			t.Errorf("the refusal %v out of the order of the keys' names and the values in a list", refusal)
		}
		lastKey, lastIndex = key, index
	}
}

// placeByTheDoc is the one place event's g tags name, as Place's doc says, apart from the code: the longest of them,
// when each is a cell, no two are of one length and each is the start of the next longer; empty for none.
func placeByTheDoc(cell *regexp.Regexp, event nostr.Event) string {
	cells := event.TagValues("g")
	slices.SortStableFunc(cells, func(a, b string) int { return len(a) - len(b) })
	place := ""
	for _, c := range cells {
		if !cell.MatchString(c) || len(c) > 12 || len(c) == len(place) || !strings.HasPrefix(c, place) {
			return ""
		}
		place = c
	}
	return place
}

// matchByTheDoc reports whether w asks for the listing event gives, as Match's doc says, from the event's own tags,
// apart from the code. A field nip99 finds malformed gives the listing nothing, so a topic or a label with an empty
// value leaves the listing without any.
func matchByTheDoc(cell *regexp.Regexp, event nostr.Event, w watch.Watch) bool {
	place := placeByTheDoc(cell, event)
	isListing := event.Kind >= 30000 && event.Kind <= 39999 && len(event.TagValues("d")) <= 1
	isNear := place != "" && slices.ContainsFunc(w.Cells, func(c string) bool { return strings.HasPrefix(place, c) })
	topics := event.TagValues("t")
	hasTopic := !slices.Contains(topics, "") &&
		slices.ContainsFunc(topics, func(topic string) bool { return slices.Contains(w.Topics, topic) })
	hasLabel := false
	for _, tag := range event.Tags {
		if len(tag) < 2 || tag[0] != "l" {
			continue
		}
		mark := "ugc"
		if len(tag) > 2 {
			mark = tag[2]
		}
		if tag[1] == "" || mark == "" {
			hasLabel = false
			break
		}
		hasLabel = hasLabel || mark == w.LabelNamespace && slices.Contains(w.Labels, tag[1])
	}
	return isListing && slices.Contains(w.Kinds, event.Kind) && isNear && (len(w.Topics) == 0 || hasTopic) &&
		(len(w.Labels) == 0 || hasLabel)
}

// fuzzWatches are watches of each shape Match tells apart: the unit tests' sample, one of any topic, one of any
// label, one of labels with no mark, and one that lists kinds of every class.
func fuzzWatches() []watch.Watch {
	anyTopic, anyLabel, unmarked, everyKind := sampleWatch(), sampleWatch(), sampleWatch(), sampleWatch()
	anyTopic.Topics = nil
	anyLabel.Labels = nil
	unmarked.LabelNamespace = "ugc"
	everyKind.Kinds = []nostr.Kind{0, 1, 20000, 30402, 30403}
	return []watch.Watch{sampleWatch(), anyTopic, anyLabel, unmarked, everyKind}
}

// FuzzMatch matches any event a relay may hand a matcher, as nip99 reads it, against watches of each shape, and holds
// Place and Match to their docs, apart from the code (placeByTheDoc, matchByTheDoc): the place is the one the listing's
// cells name, or none, and a watch matches the listings its doc says it asks for and no others. A match allocates no
// more for a longer listing, as a matcher makes one for each of a cell's watches. Its seeds hold every listing a unit
// test makes from an event.
func FuzzMatch(f *testing.F) {
	cell := newCell()
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, raw []byte) {
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return
		}
		l, _ := nip99.Read(event)
		want := placeByTheDoc(cell, event)
		if place, found := watch.Place(l); place != want || found != (want != "") {
			t.Errorf("Place = %q, %v; the doc says %q of %s", place, found, want, raw)
		}
		for _, w := range fuzzWatches() {
			var got bool
			if grown := testkit.Measure(func() { got = watch.Match(l, w) }).Bytes; grown > 1<<10 {
				t.Errorf("Match allocated %d bytes for a listing of %d", grown, len(raw))
			}
			if want := matchByTheDoc(cell, event, w); got != want {
				t.Errorf("Match = %v; the doc says %v of %s and %+v", got, want, raw, w)
			}
		}
	})
}
