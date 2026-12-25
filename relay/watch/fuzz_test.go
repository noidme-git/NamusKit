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
