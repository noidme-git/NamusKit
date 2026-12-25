package watch_test

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// now is the matcher's time in these tests: 1,800,000,000 seconds after 1970 began, as the devices' vectors take it.
var now = time.Unix(1_800_000_000, 0).UTC()

// day is a day's length.
const day = 24 * time.Hour

// sampleBody is a device's body for a watch, byte for byte as a device sends it: its keys sorted, for 30 days from
// now, with a 15-minute quiet period and a 4-byte pass.
const sampleBody = `{"cells":["tdr1v","tdr1y"],"expires":1802592000,"kinds":[30402],"labelNamespace":"ugc",` +
	`"labels":["free"],"pass":"+/8AAQ==","quietPeriodSeconds":900,"topics":["bikes","books"]}`

// samplePass is sampleBody's pass, decoded.
var samplePass = []byte{0xfb, 0xff, 0x00, 0x01}

// anyTopicBody is a device's body for a watch of any topic and label, of two kinds, asking for an alert for each
// listing: a quiet period of 0.
const anyTopicBody = `{"cells":["u4pru"],"expires":1800086400,"kinds":[1,30402],"labelNamespace":"ugc","labels":[],` +
	`"pass":"+/8AAQ==","quietPeriodSeconds":0,"topics":[]}`

// edited is sampleBody with edit applied to its keys and values, written again as JSON.
func edited(t *testing.T, edit func(fields map[string]any)) []byte {
	t.Helper()
	var fields map[string]any
	if err := json.Unmarshal([]byte(sampleBody), &fields); err != nil {
		t.Fatalf("json.Unmarshal: %v", err)
	}
	edit(fields)
	data, err := json.Marshal(fields)
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	return data
}

// set is an edit that gives key value.
func set(key string, value any) func(map[string]any) {
	return func(fields map[string]any) { fields[key] = value }
}

// without is an edit that leaves key out.
func without(key string) func(map[string]any) {
	return func(fields map[string]any) { delete(fields, key) }
}

// repeated is a list of count copies of value, as JSON reads one.
func repeated(value any, count int) []any {
	list := make([]any, count)
	for index := range list {
		list[index] = value
	}
	return list
}

// numbered is count distinct cells of length 5, as JSON reads a list of them.
func numbered(count int) []any {
	const alphabet = "0123456789bcdefghjkmnpqrstuvwxyz"
	list := make([]any, count)
	for index := range list {
		list[index] = "tdr" + string(alphabet[index/32%32]) + string(alphabet[index%32])
	}
	return list
}

func TestParseAccepts(t *testing.T) {
	tests := []struct {
		name string
		body []byte
		want watch.Watch
	}{
		{"a device's body", []byte(sampleBody), watch.Watch{
			Cells:          []string{"tdr1v", "tdr1y"},
			Topics:         []string{"bikes", "books"},
			LabelNamespace: "ugc",
			Labels:         []string{"free"},
			Kinds:          []nostr.Kind{30402},
			QuietPeriod:    15 * time.Minute,
			Pass:           samplePass,
			Expires:        time.Unix(1_802_592_000, 0).UTC(),
		}},
		{"any topic and label, two kinds, alerts as often as the limits let", []byte(anyTopicBody), watch.Watch{
			Cells:          []string{"u4pru"},
			LabelNamespace: "ugc",
			Kinds:          []nostr.Kind{1, 30402},
			QuietPeriod:    15 * time.Minute,
			Pass:           samplePass,
			Expires:        time.Unix(1_800_086_400, 0).UTC(),
		}},
		{"cells at the shortest and the longest length, in the device's order",
			edited(t, set("cells", []any{"u4pruy", "tdr"})), watch.Watch{
				Cells:          []string{"u4pruy", "tdr"},
				Topics:         []string{"bikes", "books"},
				LabelNamespace: "ugc",
				Labels:         []string{"free"},
				Kinds:          []nostr.Kind{30402},
				QuietPeriod:    15 * time.Minute,
				Pass:           samplePass,
				Expires:        time.Unix(1_802_592_000, 0).UTC(),
			}},
		{"an end past the lifetime by a device's clock running ahead, within the skew",
			edited(t, set("expires", now.Add(30*day+time.Minute).Unix())), watch.Watch{
				Cells:          []string{"tdr1v", "tdr1y"},
				Topics:         []string{"bikes", "books"},
				LabelNamespace: "ugc",
				Labels:         []string{"free"},
				Kinds:          []nostr.Kind{30402},
				QuietPeriod:    15 * time.Minute,
				Pass:           samplePass,
				Expires:        now.Add(30*day + time.Minute),
			}},
		{"a quiet period as long as the lifetime: a single alert",
			edited(t, set("quietPeriodSeconds", 30*24*3600)), watch.Watch{
				Cells:          []string{"tdr1v", "tdr1y"},
				Topics:         []string{"bikes", "books"},
				LabelNamespace: "ugc",
				Labels:         []string{"free"},
				Kinds:          []nostr.Kind{30402},
				QuietPeriod:    30 * day,
				Pass:           samplePass,
				Expires:        time.Unix(1_802_592_000, 0).UTC(),
			}},
		{"the most values and the longest words and pass the limits take",
			edited(t, func(fields map[string]any) {
				fields["cells"] = numbered(64)
				fields["topics"] = []any{strings.Repeat("t", 128)}
				fields["labelNamespace"] = strings.Repeat("n", 128)
				fields["labels"] = []any{strings.Repeat("l", 128)}
				fields["pass"] = base64.StdEncoding.EncodeToString(make([]byte, 1024))
			}), watch.Watch{
				Cells:          stringsOf(numbered(64)),
				Topics:         []string{strings.Repeat("t", 128)},
				LabelNamespace: strings.Repeat("n", 128),
				Labels:         []string{strings.Repeat("l", 128)},
				Kinds:          []nostr.Kind{30402},
				QuietPeriod:    15 * time.Minute,
				Pass:           make([]byte, 1024),
				Expires:        time.Unix(1_802_592_000, 0).UTC(),
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", test.body)
			got, err := watch.Parse(test.body, now, watch.DefaultLimits())
			if err != nil {
				t.Fatalf("Parse: %v", err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("Parse = %+v, want %+v", got, test.want)
			}
		})
	}
}

// stringsOf is a list JSON reads, as strings.
func stringsOf(list []any) []string {
	texts := make([]string, len(list))
	for index, value := range list {
		texts[index] = value.(string)
	}
	return texts
}

func TestParseRefuses(t *testing.T) {
	lifetimeEnd := now.Add(30*day + time.Minute).Unix()
	tests := []struct {
		name string
		body []byte
		want strict.Errors
	}{
		{"a key no watch has", edited(t, set("query", "bikes")), strict.Errors{at("$.query", strict.UnknownKey)}},
		{"a key in another case", []byte(strings.Replace(sampleBody, `"cells"`, `"Cells"`, 1)),
			strict.Errors{at("$.Cells", strict.KeyInAnotherCase)}},
		{"a key given twice", []byte(strings.Replace(sampleBody, `"kinds":[30402]`, `"kinds":[30402],"kinds":[1]`, 1)),
			strict.Errors{at("$.kinds", strict.DuplicateKey)}},
		{"data after the body", []byte(sampleBody + `{}`), strict.Errors{at("$", strict.TrailingData)}},
		{"a date with a fraction", []byte(strings.Replace(sampleBody, `1802592000`, `1802592000.5`, 1)),
			strict.Errors{at("$.expires", strict.BadNumber)}},
		{"a pass that isn't text", edited(t, set("pass", 7)), strict.Errors{at("$.pass", strict.WrongType)}},
		{"every key left out, in their names' order", []byte(`{}`), strict.Errors{
			at("$.cells", nostr.NoValue), at("$.expires", nostr.NoValue), at("$.kinds", nostr.NoValue),
			at("$.labelNamespace", nostr.NoValue), at("$.labels", nostr.NoValue), at("$.pass", nostr.NoValue),
			at("$.quietPeriodSeconds", nostr.NoValue), at("$.topics", nostr.NoValue),
		}},
		{"a list given as null", edited(t, set("labels", nil)), strict.Errors{at("$.labels", nostr.NoValue)}},
		{"no cells", edited(t, set("cells", []any{})), strict.Errors{at("$.cells", watch.Empty)}},
		{"a cell shorter than the limits take", edited(t, set("cells", []any{"tdr1v", "td"})),
			strict.Errors{at("$.cells[1]", watch.BadCell)}},
		{"a cell longer than the limits take", edited(t, set("cells", []any{"tdr1vxy"})),
			strict.Errors{at("$.cells[0]", watch.BadCell)}},
		{"a cell in capitals", edited(t, set("cells", []any{"TDR1V"})), strict.Errors{at("$.cells[0]", watch.BadCell)}},
		{"a cell with a letter geohash leaves out", edited(t, set("cells", []any{"tdr1a"})),
			strict.Errors{at("$.cells[0]", watch.BadCell)}},
		{"a cell given twice", edited(t, set("cells", []any{"tdr1v", "tdr1y", "tdr1v"})),
			strict.Errors{at("$.cells[2]", watch.Repeated)}},
		{"more cells than the limits take", edited(t, set("cells", numbered(65))),
			strict.Errors{at("$.cells", watch.TooMany)}},
		{"an end that has come", edited(t, set("expires", now.Unix())), strict.Errors{at("$.expires", nostr.OutOfRange)}},
		{"an end that has passed", edited(t, set("expires", now.Unix()-1)),
			strict.Errors{at("$.expires", nostr.OutOfRange)}},
		{"an end past the lifetime and the skew", edited(t, set("expires", lifetimeEnd+1)),
			strict.Errors{at("$.expires", nostr.OutOfRange)}},
		{"an end as far as a number goes", edited(t, set("expires", int64(math.MaxInt64))),
			strict.Errors{at("$.expires", nostr.OutOfRange)}},
		{"no kinds", edited(t, set("kinds", []any{})), strict.Errors{at("$.kinds", watch.Empty)}},
		{"a kind below 0", edited(t, set("kinds", []any{-1})), strict.Errors{at("$.kinds[0]", nostr.OutOfRange)}},
		{"a kind above 65,535", edited(t, set("kinds", []any{30402, 65536})),
			strict.Errors{at("$.kinds[1]", nostr.OutOfRange)}},
		{"a kind given twice", edited(t, set("kinds", []any{30402, 30402})),
			strict.Errors{at("$.kinds[1]", watch.Repeated)}},
		{"more kinds than the limits take", edited(t, set("kinds", func() []any {
			kinds := make([]any, 65)
			for index := range kinds {
				kinds[index] = 30000 + index
			}
			return kinds
		}())), strict.Errors{at("$.kinds", watch.TooMany)}},
		{"an empty label namespace", edited(t, set("labelNamespace", "")),
			strict.Errors{at("$.labelNamespace", watch.Empty)}},
		{"a label namespace longer than the limits take", edited(t, set("labelNamespace", strings.Repeat("n", 129))),
			strict.Errors{at("$.labelNamespace", watch.TooLong)}},
		{"an empty label", edited(t, set("labels", []any{""})), strict.Errors{at("$.labels[0]", watch.Empty)}},
		{"a label given twice", edited(t, set("labels", []any{"free", "free"})),
			strict.Errors{at("$.labels[1]", watch.Repeated)}},
		{"more labels than the limits take", edited(t, set("labels", repeatedWords("l", 65))),
			strict.Errors{at("$.labels", watch.TooMany)}},
		{"an empty pass", edited(t, set("pass", "")), strict.Errors{at("$.pass", watch.Empty)}},
		{"a pass that isn't base64", edited(t, set("pass", "not a pass")), strict.Errors{at("$.pass", watch.NotBase64)}},
		{"a pass without its padding", edited(t, set("pass", "+/8AAQ")), strict.Errors{at("$.pass", watch.NotBase64)}},
		{"a pass in the URL alphabet", edited(t, set("pass", "-_8AAQ==")), strict.Errors{at("$.pass", watch.NotBase64)}},
		{"a pass over two lines", edited(t, set("pass", "+/8A\nAQ==")), strict.Errors{at("$.pass", watch.NotBase64)}},
		{"a pass longer than the limits take", edited(t, set("pass", base64.StdEncoding.EncodeToString(make([]byte,
			1025)))), strict.Errors{at("$.pass", watch.TooLong)}},
		{"a quiet period below zero", edited(t, set("quietPeriodSeconds", -1)),
			strict.Errors{at("$.quietPeriodSeconds", nostr.OutOfRange)}},
		{"a quiet period past the lifetime", edited(t, set("quietPeriodSeconds", 30*24*3600+1)),
			strict.Errors{at("$.quietPeriodSeconds", nostr.OutOfRange)}},
		{"an empty topic", edited(t, set("topics", []any{"bikes", ""})), strict.Errors{at("$.topics[1]", watch.Empty)}},
		{"a topic longer than the limits take", edited(t, set("topics", []any{strings.Repeat("t", 129)})),
			strict.Errors{at("$.topics[0]", watch.TooLong)}},
		{"a topic given twice", edited(t, set("topics", repeated("bikes", 2))),
			strict.Errors{at("$.topics[1]", watch.Repeated)}},
		{"several values refused, in their keys' order", edited(t, func(fields map[string]any) {
			fields["topics"] = []any{""}
			fields["cells"] = []any{"td"}
			fields["kinds"] = []any{-1}
		}), strict.Errors{
			at("$.cells[0]", watch.BadCell), at("$.kinds[0]", nostr.OutOfRange), at("$.topics[0]", watch.Empty),
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", test.body)
			got, err := watch.Parse(test.body, now, watch.DefaultLimits())
			var refusals strict.Errors
			if !errors.As(err, &refusals) {
				t.Fatalf("Parse = %+v, %v; want refusals %v", got, err, test.want)
			}
			if !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("Parse refused %v, want %v", refusals, test.want)
			}
			if !reflect.DeepEqual(got, watch.Watch{}) {
				t.Errorf("Parse gave %+v with its refusal, want the zero Watch", got)
			}
		})
	}
}

// repeatedWords is count distinct words, each prefix and a number, as JSON reads a list of them.
func repeatedWords(prefix string, count int) []any {
	list := make([]any, count)
	for index := range list {
		list[index] = prefix + strings.Repeat("x", index)
	}
	return list
}

func TestParseRefusalsNameNoValue(t *testing.T) {
	body := edited(t, func(fields map[string]any) {
		fields["cells"] = []any{"secretcell"}
		fields["topics"] = []any{"secrettopic", "secrettopic"}
		fields["pass"] = "secret pass"
	})
	testkit.CheckSeeds(t, "FuzzParse", body)
	_, err := watch.Parse(body, now, watch.DefaultLimits())
	if err == nil {
		t.Fatal("Parse took a body with a refused cell, topic and pass")
	}
	if text := err.Error(); strings.Contains(text, "secret") {
		t.Errorf("Parse's refusal %q repeats a value", text)
	}
}

func TestParseKeepsToItsLimits(t *testing.T) {
	limits := watch.DefaultLimits()
	limits.Lengths = [2]int{4, 5}
	limits.MaxValues = 2
	limits.MaxWordBytes = 4
	limits.MaxPassBytes = 3
	limits.MaxLifetime = day
	limits.Skew = 0
	tests := []struct {
		name string
		body []byte
		want strict.Errors
	}{
		{"a cell shorter than its shortest", edited(t, set("cells", []any{"tdr"})),
			strict.Errors{at("$.cells[0]", watch.BadCell)}},
		{"a cell longer than its longest", edited(t, set("cells", []any{"tdr1vx"})),
			strict.Errors{at("$.cells[0]", watch.BadCell)}},
		{"more values than its most", edited(t, set("topics", []any{"a", "b", "c"})),
			strict.Errors{at("$.topics", watch.TooMany)}},
		{"a word longer than its longest", edited(t, set("labels", []any{"fives"})),
			strict.Errors{at("$.labels[0]", watch.TooLong)}},
		{"a pass longer than its longest", edited(t, set("pass", "+/8AAQ==")), strict.Errors{at("$.pass", watch.TooLong)}},
		{"an end past its lifetime, with no skew", edited(t, set("expires", now.Add(day).Unix()+1)),
			strict.Errors{at("$.expires", nostr.OutOfRange)}},
		{"a quiet period past its lifetime", edited(t, set("quietPeriodSeconds", 24*3600+1)),
			strict.Errors{at("$.quietPeriodSeconds", nostr.OutOfRange)}},
	}
	base := func(fields map[string]any) {
		fields["cells"] = []any{"tdr1"}
		fields["topics"] = []any{"bike"}
		fields["labelNamespace"] = "ugc"
		fields["labels"] = []any{"free"}
		fields["pass"] = "+/8A"
		fields["expires"] = now.Add(day).Unix()
		fields["quietPeriodSeconds"] = 900
	}
	if _, err := watch.Parse(edited(t, base), now, limits); err != nil {
		t.Fatalf("Parse refused a body within the limits: %v", err)
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var body map[string]any
			if err := json.Unmarshal(test.body, &body); err != nil {
				t.Fatalf("json.Unmarshal: %v", err)
			}
			within := edited(t, func(fields map[string]any) {
				base(fields)
				for _, refusal := range test.want {
					key := strings.TrimPrefix(refusal.Path, "$.")
					if at := strings.IndexByte(key, '['); at >= 0 {
						key = key[:at]
					}
					fields[key] = body[key]
				}
			})
			_, err := watch.Parse(within, now, limits)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("Parse = %v, want refusals %v", err, test.want)
			}
		})
	}
}

// A device's quiet period is the least time it asks for between two alerts, so a watch takes the limits'
// MinQuietPeriod in place of a shorter one, which keeps the device's promise and the operator's both.
func TestParseRaisesAQuietPeriodToTheLimitsLeast(t *testing.T) {
	tests := []struct {
		name  string
		body  []byte
		floor time.Duration
		want  time.Duration
	}{
		{"an alert for each listing, under the default limits: one each 15 minutes", []byte(anyTopicBody),
			watch.DefaultLimits().MinQuietPeriod, 15 * time.Minute},
		{"an alert for each listing, with no least", []byte(anyTopicBody), 0, 0},
		{"a second under the least", edited(t, set("quietPeriodSeconds", 899)), 15 * time.Minute, 15 * time.Minute},
		{"the least itself", edited(t, set("quietPeriodSeconds", 900)), 15 * time.Minute, 15 * time.Minute},
		{"a second past the least, the device's own", edited(t, set("quietPeriodSeconds", 901)), 15 * time.Minute,
			901 * time.Second},
		{"a least as long as the lifetime: a single alert", edited(t, set("quietPeriodSeconds", 900)), 30 * day,
			30 * day},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			limits := watch.DefaultLimits()
			limits.MinQuietPeriod = test.floor
			got, err := watch.Parse(test.body, now, limits)
			if err != nil {
				t.Fatalf("Parse: %v", err)
			}
			if got.QuietPeriod != test.want {
				t.Errorf("QuietPeriod = %v, want %v", got.QuietPeriod, test.want)
			}
		})
	}
}

func TestLimitsCheck(t *testing.T) {
	if err := watch.DefaultLimits().Check(); err != nil {
		t.Fatalf("DefaultLimits().Check() = %v", err)
	}
	tests := []struct {
		name string
		edit func(*watch.Limits)
	}{
		{"a shortest cell below 1", func(l *watch.Limits) { l.Lengths = [2]int{0, 6} }},
		{"a shortest cell past the longest", func(l *watch.Limits) { l.Lengths = [2]int{5, 4} }},
		{"a longest cell past 12", func(l *watch.Limits) { l.Lengths = [2]int{3, 13} }},
		{"no values", func(l *watch.Limits) { l.MaxValues = 0 }},
		{"no word's bytes", func(l *watch.Limits) { l.MaxWordBytes = 0 }},
		{"no pass's bytes", func(l *watch.Limits) { l.MaxPassBytes = 0 }},
		{"no listing told apart", func(l *watch.Limits) { l.MaxCounted = 0 }},
		{"no lifetime", func(l *watch.Limits) { l.MaxLifetime = 0 }},
		{"a skew below zero", func(l *watch.Limits) { l.Skew = -time.Second }},
		{"a lifetime and a skew past what a duration holds", func(l *watch.Limits) {
			l.MaxLifetime = math.MaxInt64
			l.Skew = time.Second
		}},
		{"a least quiet period below zero", func(l *watch.Limits) { l.MinQuietPeriod = -time.Second }},
		{"a least quiet period past the lifetime", func(l *watch.Limits) {
			l.MinQuietPeriod = l.MaxLifetime + time.Second
		}},
		{"a least quiet period of 900 nanoseconds, not whole seconds", func(l *watch.Limits) { l.MinQuietPeriod = 900 }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			limits := watch.DefaultLimits()
			test.edit(&limits)
			if err := limits.Check(); !errors.Is(err, watch.ErrLimits) {
				t.Errorf("Check() = %v, want ErrLimits", err)
			}
			if _, err := watch.Parse([]byte(sampleBody), now, limits); !errors.Is(err, watch.ErrLimits) {
				t.Errorf("Parse with the limits = %v, want ErrLimits", err)
			}
		})
	}
}

func TestDefaultLimits(t *testing.T) {
	want := watch.Limits{
		Lengths:        [2]int{3, 6},
		MaxValues:      64,
		MaxWordBytes:   128,
		MaxPassBytes:   1024,
		MaxLifetime:    30 * day,
		Skew:           time.Minute,
		MaxCounted:     32,
		MinQuietPeriod: 15 * time.Minute,
	}
	if got := watch.DefaultLimits(); got != want {
		t.Errorf("DefaultLimits() = %+v, want %+v", got, want)
	}
}

// at is a refusal of problem at path.
func at(path string, problem strict.Problem) strict.Error {
	return strict.Error{Path: path, Problem: problem}
}
