package harness

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
	"github.com/noidme-git/NamusKit/relay/render"
)

// The probes. A fact's tagged test asks strfry what it does by sending it what a probe makes, and reads what strfry
// did into the fact's answer. What a probe makes and how its reading reads are here, behind no tag, so the module's
// own tests check them where strfry doesn't run.

// The most the probes send: filters in one request, and bytes of values in one list. Each request fits in a message
// strfry reads, under the configuration the harness renders (TestTheProbesRequestsFitInAMessageStrfryReads).
const (
	filtersAtMost = 4096
	itemsAtMost   = 120000
)

// renderedSetting is the number strfry.conf sets name to, as the harness renders it for a relay with no write policy.
func renderedSetting(name string) (int64, error) {
	release, err := Pinned()
	if err != nil {
		return 0, err
	}
	in, err := instanceOf(1, release, Options{})
	if err != nil {
		return 0, err
	}
	files, err := render.Render(in, fstest.MapFS{})
	if err != nil {
		return 0, err
	}
	for _, f := range files {
		if f.Path != "host"+strfryConf {
			continue
		}
		for line := range strings.Lines(string(f.Data)) {
			key, value, isSetting := strings.Cut(line, "=")
			if isSetting && strings.TrimSpace(key) == name {
				return strconv.ParseInt(strings.TrimSpace(value), 10, 64)
			}
		}
	}
	return 0, fmt.Errorf("strfry.conf, as the harness renders it, sets no %s", name)
}

// repeated is n copies of filter.
func repeated(filter nostr.Filter, n int64) []nostr.Filter {
	filters := make([]nostr.Filter, n)
	for index := range filters {
		filters[index] = filter
	}
	return filters
}

// overHalf is the fewest bytes two lists of values must each take to take more than bytes together: so a cap on
// each list that lets bytes through lets them through, and a cap on them together doesn't.
func overHalf(bytes int64) int64 {
	return bytes/2 + 1
}

// largest is the largest n from low to high that served takes, found by halves, for a served that takes each n up to
// some bound and none above it; low - 1 when it takes none.
func largest(low, high int64, served func(n int64) bool) int64 {
	if !served(low) {
		return low - 1
	}
	for low < high {
		if middle := low + (high-low+1)/2; served(middle) {
			low = middle
		} else {
			high = middle - 1
		}
	}
	return low
}

// longestTagValue is the longest tag value the probes send, the longest strfry takes in a filter.
const longestTagValue = 255

// tagValues are distinct tag values that take bytes bytes together: as many of the longest strfry takes as fit, then
// one shorter, each of the longest told apart by its number at its start, and the shorter by its length.
func tagValues(bytes int64) []string {
	values := make([]string, 0, bytes/longestTagValue+1)
	for number := range bytes / longestTagValue {
		label := strconv.FormatInt(number, 10) + "."
		values = append(values, label+strings.Repeat("v", longestTagValue-len(label)))
	}
	if rest := bytes % longestTagValue; rest > 0 {
		values = append(values, strings.Repeat("r", int(rest)))
	}
	return values
}

// importProbeSources are the sources the import probe tells apart, as the plugin's protocol names them.
func importProbeSources() []policy.SourceType {
	return []policy.SourceType{policy.SourceIPv4, policy.SourceIPv6, policy.SourceImport, policy.SourceStream,
		policy.SourceSync}
}

// markerKind is the kind that marks the import probe's events for the source at index in importProbeSources.
func markerKind(index int) nostr.Kind {
	return nostr.Kind(1001 + index)
}

// reaction is a reaction's kind (NIP-25), which the import probe's write policy refuses.
const reaction nostr.Kind = 7

// importProbeProfile is the import probe's write policy, as relay-policy reads a profile: for each source, a rate rule
// that lets through one event of the source's marker kind from that source and refuses the next; then a kinds rule
// that takes the marker kinds alone, so it refuses a reaction. Called with a source, the plugin keeps one event of
// that source's marker kind, both of each other's, and no reaction; strfry keeps every event it doesn't call it for.
func importProbeProfile() []byte {
	rules := []map[string]any{}
	markers := []nostr.Kind{}
	for index, source := range importProbeSources() {
		markers = append(markers, markerKind(index))
		rules = append(rules, map[string]any{"rule": "rate", "options": map[string]any{
			"id": "paces-" + strings.ToLower(string(source)), "network": map[string]any{"burst": 1, "perSecond": 0.001},
			"kinds": []nostr.Kind{markerKind(index)}, "sources": []policy.SourceType{source}}})
	}
	rules = append(rules, map[string]any{"rule": "kinds", "options": map[string]any{"accept": markers}})
	data, err := json.Marshal(map[string]any{"v": 1, "rules": rules})
	if err != nil {
		panic("harness: the import probe's profile is made of values JSON writes: " + err.Error())
	}
	return data
}

// importProbeEvents are the events the import probe imports, dated at: two of each source's marker kind, in the
// sources' order, then a reaction; each signed by the probe's test key.
func importProbeEvents(at int64) ([]nostr.Event, error) {
	signer := nostrtest.NewSigner("harness-import-probe")
	var events []nostr.Event
	sign := func(kind nostr.Kind, content string) error {
		event, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: at, Kind: kind, Content: content})
		events = append(events, event)
		return err
	}
	for index := range importProbeSources() {
		for _, content := range []string{"the first of its kind", "the second of its kind"} {
			if err := sign(markerKind(index), content); err != nil {
				return nil, err
			}
		}
	}
	if err := sign(reaction, "+"); err != nil {
		return nil, err
	}
	return events, nil
}

// pluginCallOf reads which of the import probe's events strfry kept, by their IDs, into import-calls-the-plugin's
// answer: strfry didn't call the plugin when it kept every one; it called it with a source when it kept one event of
// that source's marker kind, both of each other's, and no reaction. It gives an error for anything else, which no
// source the plugin may be called with keeps.
func pluginCallOf(sent []nostr.Event, kept map[string]bool) (*pluginCall, error) {
	keptOf, keptCount := map[nostr.Kind]int{}, 0
	for _, event := range sent {
		if kept[event.ID] {
			keptOf[event.Kind]++
			keptCount++
		}
	}
	if keptCount == len(sent) {
		called, none := false, policy.SourceType("")
		return &pluginCall{Called: &called, SourceType: &none}, nil
	}
	var paced []policy.SourceType
	for index, source := range importProbeSources() {
		if keptOf[markerKind(index)] == 1 {
			paced = append(paced, source)
		}
	}
	if keptOf[reaction] != 0 || len(paced) != 1 || len(keptOf) != len(importProbeSources()) {
		return nil, fmt.Errorf("strfry kept %d of the probe's %d events, of each kind %v, as no source the plugin may "+
			"be called with keeps them", keptCount, len(sent), keptOf)
	}
	called := true
	return &pluginCall{Called: &called, SourceType: &paced[0]}, nil
}

// expiredDeletionOf reads what a run saw of two events that expire at once into expired-deletion's answer: whether
// strfry deleted the one written first, when it last served it, and whether it still served the one written last
// once it had. A run that saw the first served until lastServed saw strfry keep it that long past expiry, so the
// answer's withinSeconds is that time in whole seconds, rounded up, and at least 1; and no deletion gives no seconds
// and keeps nothing.
func expiredDeletionOf(keptTheLast, deleted bool, expiry, lastServed time.Time) *expiredDeletion {
	within := int64(0)
	if deleted {
		within = max(1, int64(math.Ceil(lastServed.Sub(expiry).Seconds())))
	}
	keeps := keptTheLast && deleted
	return &expiredDeletion{Deletes: &deleted, WithinSeconds: &within, KeepsTheLastWritten: &keeps}
}

func TestRenderedSettingReadsStrfryConfAsTheHarnessRendersIt(t *testing.T) {
	for name, want := range map[string]int64{"rejectEventsOlderThanSeconds": 94608000, "maxReqFilterSize": 200,
		"maxWebsocketPayloadSize": 131072} {
		if got, err := renderedSetting(name); got != want || err != nil {
			t.Errorf("%s: got %d, %v; want %d", name, got, err, want)
		}
	}
	if got, err := renderedSetting("noSuchSetting"); err == nil {
		t.Errorf("a setting strfry.conf doesn't hold: got %d, want an error", got)
	}
}

func TestLargestFindsTheBoundByHalves(t *testing.T) {
	for _, bound := range []int64{0, 1, 2, 7, 200, 4095, 4096, 5000} {
		asked := 0
		got := largest(1, 4096, func(n int64) bool {
			asked++
			return n <= bound
		})
		if want := min(bound, 4096); got != want || asked > 14 {
			t.Errorf("bound %d: got %d after %d questions, want %d after at most 14", bound, got, asked, want)
		}
	}
}

func TestTagValuesAreDistinctAndTakeTheBytesAsked(t *testing.T) {
	for _, bytes := range []int64{1, 254, 255, 256, 510, 49151, 65535, 65536, 120000} {
		values := tagValues(bytes)
		total, seen := int64(0), map[string]bool{}
		for _, value := range values {
			if len(value) < 1 || len(value) > 255 || seen[value] {
				t.Fatalf("%d bytes: a value of %d bytes, or one given twice", bytes, len(value))
			}
			seen[value] = true
			total += int64(len(value))
		}
		if total != bytes {
			t.Errorf("%d bytes: the values take %d", bytes, total)
		}
	}
}

func TestTheProbesRequestsFitInAMessageStrfryReads(t *testing.T) {
	most, err := renderedSetting("maxWebsocketPayloadSize")
	if err != nil {
		t.Fatal(err)
	}
	halves := func(letters ...string) nostr.Filter {
		filter := nostr.Filter{Tags: map[string][]string{}}
		for _, letter := range letters {
			filter.Tags[letter] = tagValues(overHalf(itemsAtMost))
		}
		return filter
	}
	kinds := make([]nostr.Kind, filtersAtMost+1)
	for index := range kinds {
		kinds[index] = nostr.Kind(index)
	}
	for name, filters := range map[string][]nostr.Filter{
		"the most filters":            repeated(nostr.Filter{Kinds: []nostr.Kind{1}}, filtersAtMost),
		"one filter of one more kind": {{Kinds: kinds}},
		"the most bytes of values":    {{Tags: map[string][]string{"t": tagValues(itemsAtMost)}}},
		"two lists of over half":      {halves("t", "d")},
		"two filters of over half":    {halves("t"), halves("t")},
	} {
		request, err := nostr.RequestMessage(readSubscription, filters...)
		if err != nil || int64(len(request)) > most {
			t.Errorf("%s: a request of %d bytes (%v), and strfry reads one of %d at most", name, len(request), err, most)
		}
	}
}

func TestTheImportProbeTellsEachSourceApart(t *testing.T) {
	var rules profile.Registry
	shape.Register(&rules)
	access.Register(&rules)
	loaded, err := profile.Load(fstest.MapFS{"policy.json": {Data: importProbeProfile()}}, "policy.json")
	if err != nil {
		t.Fatal(err)
	}
	chain, err := profile.Build(loaded, profile.Deps{Rules: &rules})
	if err != nil {
		t.Fatalf("relay-policy wouldn't build the import probe's profile: %v", err)
	}
	now := time.Unix(1767225600, 0)
	sent, err := importProbeEvents(now.Unix())
	if err != nil {
		t.Fatal(err)
	}
	for _, source := range importProbeSources() {
		t.Run(string(source), func(t *testing.T) {
			facts := &policytest.Facts{}
			kept := map[string]bool{}
			for _, event := range sent {
				raw, _ := event.MarshalJSON()
				in := policy.Input{Event: event, Raw: raw, Source: policy.Source{Type: source}, Received: now, Now: now}
				if source == policy.SourceIPv4 || source == policy.SourceIPv6 {
					in.Source.Network = "network:probe"
				}
				decision := chain.Decide(in, facts)
				chain.Commit(in, decision, facts)
				kept[event.ID] = decision.Action == policy.Accept
			}
			got, err := pluginCallOf(sent, kept)
			if err != nil || got.Called == nil || !*got.Called || got.SourceType == nil || *got.SourceType != source {
				t.Errorf("got %s, %v; want the plugin called with %s", written(got), err, source)
			}
		})
	}
}

func TestPluginCallOfReadsWhatStrfryKept(t *testing.T) {
	sent, err := importProbeEvents(1767225600)
	if err != nil {
		t.Fatal(err)
	}
	every, none := map[string]bool{}, map[string]bool{}
	for _, event := range sent {
		every[event.ID] = true
	}
	if got, err := pluginCallOf(sent, every); err != nil || written(got) != `{"called":false,"sourceType":""}` {
		t.Errorf("every event kept: got %s, %v; want the plugin not called", written(got), err)
	}
	reactionAlone := map[string]bool{sent[len(sent)-1].ID: true}
	firstOfEach := map[string]bool{}
	for index := 0; index+1 < len(sent); index += 2 {
		firstOfEach[sent[index].ID], firstOfEach[sent[index+1].ID] = true, false
	}
	for name, kept := range map[string]map[string]bool{"none kept": none, "the reaction alone": reactionAlone,
		"one of each marker kind": firstOfEach} {
		if got, err := pluginCallOf(sent, kept); err == nil {
			t.Errorf("%s: got %s, want an error, as no source the plugin is called with keeps that", name, written(got))
		}
	}
}

func TestExpiredDeletionOfReadsWhatARunSaw(t *testing.T) {
	expiry := time.Unix(1767225600, 0)
	tests := []struct {
		name        string
		keptTheLast bool
		deleted     bool
		lastServed  time.Time
		want        string
	}{
		{"deleted within its first second", true, true, expiry.Add(-300 * time.Millisecond),
			`{"deletes":true,"withinSeconds":1,"keepsTheLastWritten":true}`},
		{"deleted after it was served 8.2 seconds past its expiry", true, true, expiry.Add(8200 * time.Millisecond),
			`{"deletes":true,"withinSeconds":9,"keepsTheLastWritten":true}`},
		{"served exactly 9 seconds past", false, true, expiry.Add(9 * time.Second),
			`{"deletes":true,"withinSeconds":9,"keepsTheLastWritten":false}`},
		{"never deleted", true, false, expiry.Add(time.Minute),
			`{"deletes":false,"withinSeconds":0,"keepsTheLastWritten":false}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := written(expiredDeletionOf(test.keptTheLast, test.deleted, expiry, test.lastServed)); got != test.want {
				t.Errorf("got %s, want %s", got, test.want)
			}
		})
	}
}
