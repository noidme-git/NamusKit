package query_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log/slog"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sampleAuthor is a public key, as 64 lowercase hex digits.
const sampleAuthor = "cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd"

// A query, and its area, show as counts in every form a log may write them: never a word, a value, a cell, an author
// or a place.
func TestAQueryShowsOnlyCounts(t *testing.T) {
	search := `bicycle "carbon frame" spec:colour=crimson price:1234..5678 near:tdr1wx within:0 include:sold ` +
		"after:" + sampleCursorText
	filter := nostr.Filter{
		Authors: []string{sampleAuthor},
		Kinds:   []nostr.Kind{30402},
		Tags:    map[string][]string{"g": {"tdr1w"}, "t": {"cycles", "sport"}},
		Search:  &search,
	}
	testkit.CheckSeeds(t, "FuzzParse", []byte(search))
	q, err := newParser(t, query.Limits{}).Parse(filter)
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	secrets := []string{"bicycle", "carbon", "frame", "colour", "crimson", "1234", "5678", "tdr1w", "cycles",
		"sport", sampleAuthor[:16], "12.96", "77.63", sampleCursorText[:16], sampleID[:16], "sold"}
	var jsonLog, textLog bytes.Buffer
	undated := &slog.HandlerOptions{ReplaceAttr: func(_ []string, attr slog.Attr) slog.Attr {
		if attr.Key == slog.TimeKey {
			return slog.Attr{}
		}
		return attr
	}}
	slog.New(slog.NewJSONHandler(&jsonLog, undated)).Info("search", "query", q, "area", q.Area)
	slog.New(slog.NewTextHandler(&textLog, undated)).Info("search", "query", q, "area", *q.Area)
	encoded, err := json.Marshal(struct {
		Query query.Query
		Area  *query.Area
	}{q, q.Area})
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	outputs := map[string]string{
		"String":               q.String(),
		"%v":                   fmt.Sprintf("%v", q),
		"%+v":                  fmt.Sprintf("%+v", q),
		"%#v":                  fmt.Sprintf("%#v", q),
		"%s":                   fmt.Sprintf("%s", q),
		"%q":                   fmt.Sprintf("%q", q),
		"%x":                   fmt.Sprintf("%x", q),
		"%d":                   fmt.Sprintf("%d", q),
		"a pointer":            fmt.Sprintf("%+v", &q),
		"in a slice":           fmt.Sprint([]query.Query{q}),
		"in a struct":          fmt.Sprintf("%+v", struct{ Q query.Query }{q}),
		"the area's String":    q.Area.String(),
		"the area":             fmt.Sprintf("%+v", *q.Area),
		"the area's pointer":   fmt.Sprintf("%#v", q.Area),
		"json":                 string(encoded),
		"slog's JSON handler":  jsonLog.String(),
		"slog's text handler":  textLog.String(),
		"an Error with the %v": fmt.Errorf("searching %v", q).Error(),
	}
	for name, output := range outputs {
		for _, secret := range secrets {
			if strings.Contains(output, secret) {
				t.Errorf("%s shows %q: %s", name, secret, output)
			}
		}
	}
	want := "query(sort=relevance words=1 phrases=1 specs=1 includes=1 cells=1 kinds=1 authors=1 ids=0 tags=3 " +
		"price=1 near=1 after=1)"
	if got := q.String(); got != want {
		t.Errorf("String() = %q, want %q", got, want)
	}
	if got, want := q.Area.String(), "area(length=6 cells=1)"; got != want {
		t.Errorf("the area's String() = %q, want %q", got, want)
	}
}

// A query made by hand shows only counts too: a sort that isn't one sort: names may be a person's text.
func TestAHandMadeQueryShowsOnlyCounts(t *testing.T) {
	q := query.Query{Sort: "bicycle", Words: []string{"carbon"}}
	if got, want := fmt.Sprint(q), "query(sort=other words=1 phrases=0 specs=0 includes=0 cells=0 kinds=0 "+
		"authors=0 ids=0 tags=0 price=0 near=0 after=0)"; got != want {
		t.Errorf("fmt.Sprint = %q, want %q", got, want)
	}
	if got, want := fmt.Sprint(query.Area{}), "area(length=0 cells=0)"; got != want {
		t.Errorf("an empty area: %q, want %q", got, want)
	}
}
