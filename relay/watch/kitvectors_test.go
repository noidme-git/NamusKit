package watch_test

import (
	"cmp"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/vectors"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// areaWatchInput is what the kit's registrar is asked to do: register or unregister the watch of an ID; and for a
// registration, the cover's cells in its order, the topics and the labels a post must have one of, the labels'
// namespace, the kinds, the least time between two alerts and how long the watch lasts, in seconds, the device's time
// it registers at, and its sealed push pass, in base64.
type areaWatchInput struct {
	Operation          string   `json:"operation"`
	ID                 string   `json:"id"`
	Cells              []string `json:"cells"`
	Topics             []string `json:"topics"`
	Labels             []string `json:"labels"`
	LabelNamespace     string   `json:"labelNamespace"`
	Kinds              []int    `json:"kinds"`
	QuietPeriodSeconds int64    `json:"quietPeriodSeconds"`
	LifetimeSeconds    int64    `json:"lifetimeSeconds"`
	Now                int64    `json:"now"`
	Pass               string   `json:"pass"`
}

// areaWatchExpect is the request the kit sends: its method and its path, the ID one percent-encoded segment under
// /watch/v1/, and for a registration its content type and its body, as sent; or a refusal, for a registration the kit
// sends nothing for.
type areaWatchExpect struct {
	Method      string `json:"method"`
	Path        string `json:"path"`
	ContentType string `json:"contentType"`
	Body        string `json:"body"`
	Refused     bool   `json:"refused"`
}

// kitOwner is the key the watches' requests are signed by, as a matcher keeps their watches under it: a test key no
// one holds. The kit's http-auth vectors sign such requests.
var kitOwner = strings.Repeat("3c", 32)

// kitLimits are a matcher's default limits on a clock that agrees with the device's, so with no skew, and with no
// least quiet period, so a watch keeps the quiet period its device asks for. They take no more than the defaults: a
// matcher with its default minute of skew and 15-minute least quiet period takes every body they take.
func kitLimits() watch.Limits {
	limits := watch.DefaultLimits()
	limits.Skew = 0
	limits.MinQuietPeriod = 0
	return limits
}

// Parse reads every registration the kit sends as the watch its device asked for, at the device's time: the cover's
// cells in its order, its topics, labels, label namespace and kinds, its quiet period, no longer than its lifetime, its
// pass, and its end, its lifetime from its time; and refuses, at its end, the body of a registration the kit refuses
// to send, a lifetime past the 30 days both take. Each request names its watch's ID in one segment of its path, which
// decodes to a key a matcher keeps a watch under. The kit has written the area, so a run without it fails.
func TestAreaWatchVectors(t *testing.T) {
	vectors.Require(t, "area-watch").Run(t, func(t *testing.T, c vectors.Case) {
		var input areaWatchInput
		var expect areaWatchExpect
		c.Decode(t, &input, &expect)
		registers := input.Operation == "register"
		switch {
		case registers && expect.Refused && expect.Method == "" && expect.Path == "" && expect.Body == "":
			checkRefusedWatch(t, input)
			return
		case registers && !expect.Refused && expect.Method == "PUT" && expect.Body != "":
			checkWatch(t, input, expect)
		case input.Operation == "unregister" && !expect.Refused && expect.Method == "DELETE" && expect.Body == "":
		default:
			t.Fatal("its expect isn't a registration's PUT with a body, an unregistration's DELETE, or a refusal")
		}
		segment, found := strings.CutPrefix(expect.Path, "/watch/v1/")
		id, err := url.PathUnescape(segment)
		switch {
		case !found || strings.Contains(segment, "/"):
			t.Fatalf("its path %q isn't one segment under /watch/v1/", expect.Path)
		case err != nil || id != input.ID:
			t.Fatalf("its path's segment decodes to %q, %v; want the ID %q", id, err, input.ID)
		}
		if err := (watch.Key{Owner: kitOwner, ID: id}).Check(); err != nil {
			t.Fatalf("the key of its ID: %v", err)
		}
	})
}

// checkWatch checks that Parse reads a registration's body as the watch its device asked for.
func checkWatch(t *testing.T, input areaWatchInput, expect areaWatchExpect) {
	t.Helper()
	got, err := watch.Parse([]byte(expect.Body), time.Unix(input.Now, 0), kitLimits())
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	pass, err := base64.StdEncoding.DecodeString(input.Pass)
	if err != nil {
		t.Fatalf("its pass: %v", err)
	}
	var kinds []nostr.Kind
	for _, kind := range input.Kinds {
		kinds = append(kinds, nostr.Kind(kind))
	}
	quiet := time.Duration(min(input.QuietPeriodSeconds, input.LifetimeSeconds)) * time.Second
	ends := time.Unix(input.Now+input.LifetimeSeconds, 0).UTC()
	switch {
	case !slices.Equal(got.Cells, input.Cells):
		t.Fatalf("Cells = %q, want the cover's %q", got.Cells, input.Cells)
	case !sameItems(got.Topics, input.Topics):
		t.Fatalf("Topics = %q, want %q", got.Topics, input.Topics)
	case !sameItems(got.Labels, input.Labels) || got.LabelNamespace != input.LabelNamespace:
		t.Fatalf("Labels = %q in %q, want %q in %q", got.Labels, got.LabelNamespace, input.Labels,
			input.LabelNamespace)
	case !sameItems(got.Kinds, kinds):
		t.Fatalf("Kinds = %v, want %v", got.Kinds, kinds)
	case got.QuietPeriod != quiet:
		t.Fatalf("QuietPeriod = %v, want %v", got.QuietPeriod, quiet)
	case !slices.Equal(got.Pass, pass):
		t.Fatalf("Pass = %x, want %x", got.Pass, pass)
	case !got.Expires.Equal(ends):
		t.Fatalf("Expires = %v, want %v", got.Expires, ends)
	}
}

// checkRefusedWatch checks that Parse refuses, at its end, the body of a registration the kit refuses to send: the
// body a device that sent it anyway would write, as the kit writes every other.
func checkRefusedWatch(t *testing.T, input areaWatchInput) {
	t.Helper()
	_, err := watch.Parse(bodyOf(t, input), time.Unix(input.Now, 0), kitLimits())
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, strict.Errors{at("$.expires", nostr.OutOfRange)}) {
		t.Fatalf("Parse: %v; want the end refused, out of range", err)
	}
}

// bodyOf is the body of a registration as the kit writes it: its end its lifetime from its time, and its quiet
// period no longer than its lifetime.
func bodyOf(t *testing.T, input areaWatchInput) []byte {
	t.Helper()
	body, err := json.Marshal(map[string]any{
		"cells":              input.Cells,
		"expires":            input.Now + input.LifetimeSeconds,
		"kinds":              input.Kinds,
		"labelNamespace":     input.LabelNamespace,
		"labels":             input.Labels,
		"pass":               input.Pass,
		"quietPeriodSeconds": min(input.QuietPeriodSeconds, input.LifetimeSeconds),
		"topics":             input.Topics,
	})
	if err != nil {
		t.Fatalf("its body: %v", err)
	}
	return body
}

// sameItems reports whether two lists hold the same items, whatever their order: a watch's topics, labels and kinds
// are sets, which the kit sends sorted.
func sameItems[T cmp.Ordered](got, want []T) bool {
	return slices.Equal(slices.Sorted(slices.Values(got)), slices.Sorted(slices.Values(want)))
}

// coveringInput is a circle the kit covers: its centre, its radius in metres, the cells' length and the most cells.
type coveringInput struct {
	Operation    string  `json:"operation"`
	Latitude     float64 `json:"latitude"`
	Longitude    float64 `json:"longitude"`
	RadiusMeters float64 `json:"radiusMeters"`
	Length       int     `json:"length"`
	Limit        int     `json:"limit"`
}

// coveringExpect is the cells of the kit's covering, in its order.
type coveringExpect struct {
	Cells []string `json:"cells"`
}

// coveringsWithCells are the geohash area's coverings that make cells: what a watch of an area holds. A covering past
// its limit makes none, and a device covers its area at a coarser length instead.
func coveringsWithCells(t *testing.T) vectors.Area {
	t.Helper()
	area := vectors.Require(t, "geohash")
	var coverings []vectors.Case
	for _, c := range area.Cases {
		var input struct {
			Operation string `json:"operation"`
		}
		var expect struct {
			Cells []string `json:"cells"`
		}
		if err := json.Unmarshal(c.Input, &input); err != nil {
			t.Fatalf("case %q: its operation: %v", c.Name, err)
		}
		if err := json.Unmarshal(c.Expect, &expect); err != nil {
			t.Fatalf("case %q: its cells: %v", c.Name, err)
		}
		if input.Operation == "covering" && expect.Cells != nil {
			coverings = append(coverings, c)
		}
	}
	if len(coverings) == 0 {
		t.Fatal("the geohash area has no covering that makes cells")
	}
	area.Cases = coverings
	return area
}

// A matcher with its default limits takes a watch of every covering the kit makes, and keeps its cells in the
// covering's order. The kit has written the area, so a run without it fails.
func TestCoveringCellsVectors(t *testing.T) {
	coveringsWithCells(t).Run(t, func(t *testing.T, c vectors.Case) {
		var input coveringInput
		var expect coveringExpect
		c.Decode(t, &input, &expect)
		registration := areaWatchInput{Cells: expect.Cells, Topics: []string{}, Labels: []string{},
			LabelNamespace: "ugc", Kinds: []int{30402}, QuietPeriodSeconds: 900, LifetimeSeconds: 86400,
			Now: 1_800_000_000, Pass: "+/8AAQ=="}
		got, err := watch.Parse(bodyOf(t, registration), time.Unix(registration.Now, 0), watch.DefaultLimits())
		if err != nil {
			t.Fatalf("Parse of a watch of the covering's %d cells: %v", len(expect.Cells), err)
		}
		if !slices.Equal(got.Cells, expect.Cells) {
			t.Fatalf("Cells = %q, want the covering's %q", got.Cells, expect.Cells)
		}
	})
}
