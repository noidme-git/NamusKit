//go:build harness

package harness

import (
	"context"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// The facts, as strfry shows them. Each test here runs strfry and observes one fact's answer, by a probe or by
// replaying the fact's store cases, then holds it to the facts file's record (judgeRun): it fails, giving what it
// observed, while the fact is unknown or the run disagrees, so each run checks every answer recorded, whether read from
// strfry's source or observed by a run before.

// settle is how long after a date begins the tests send what's due on it, so strfry's clock, which reads whole
// seconds, reads that date.
const settle = 100 * time.Millisecond

// deletionWait is how long past an expiry the expired-deletion test waits for strfry to delete the expired event.
const deletionWait = time.Minute

// judgeRun holds what the test observed of the fact with the ID given to the facts file's record (judge), failing the
// test, saying what it observed, where they differ or the fact is unknown.
func judgeRun(t *testing.T, id string, observed any) {
	t.Helper()
	if err := readFactsFile(t).judge(id, observed); err != nil {
		t.Error(err)
	}
}

// waitUntil waits until date, in seconds since 1970, has begun, and settle more.
func waitUntil(date int64) {
	time.Sleep(time.Until(time.Unix(date, 0).Add(settle)))
}

// signedProbe is an event of the kind given, dated at, signed by the probes' test key, with content that tells it from
// its likes, and the tags given.
func signedProbe(t *testing.T, kind nostr.Kind, at int64, content string, tags ...[]string) nostr.Event {
	t.Helper()
	event, err := nostrtest.NewSigner("harness-probe").Sign(context.Background(), nostr.Event{CreatedAt: at, Kind: kind,
		Tags: tags, Content: content})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// publishAccepted publishes each event to the relay, failing the test when the relay refuses one.
func publishAccepted(t *testing.T, relay *Relay, events ...nostr.Event) {
	t.Helper()
	for _, event := range events {
		if answer := relay.Publish(t, event); !answer.Accepted {
			t.Fatalf("strfry refused an event the probe needs it to take: %q", answer.Text)
		}
	}
}

// serves reports whether the relay serves the event with the ID given, failing the test when it refuses the read.
func serves(t *testing.T, relay *Relay, id string) bool {
	t.Helper()
	answer := relay.Read(t, nostr.Filter{IDs: []string{id}})
	if answer.Refusal != "" {
		t.Fatalf("strfry refused a read of one event: %q", answer.Refusal)
	}
	return len(answer.Events) == 1
}

// importLines are events as strfry import reads them: each as JSON, on a line of its own.
func importLines(t *testing.T, events ...nostr.Event) []byte {
	t.Helper()
	var lines []byte
	for _, event := range events {
		data, err := event.MarshalJSON()
		if err != nil {
			t.Fatal(err)
		}
		lines = append(append(lines, data...), '\n')
	}
	return lines
}

// judgeStoreFact replays each store case of the fact with the ID given on a relay of its own, a subtest each, and
// holds strfry's outcome of every case, by the case's name, to the fact's record (judgeRun). A case with no outcome
// leaves the fact unjudged: one that skipped, where Docker can't run the relay, skips the test too, and one that
// failed fails it.
func judgeStoreFact(t *testing.T, id string) {
	t.Helper()
	cases := storeCases(t)
	outcomes := map[string]storeOutcome{}
	for _, name := range casesOf(id) {
		passed := t.Run(name, func(t *testing.T) {
			outcomes[name] = replayOnStrfry(t, cases[name])
		})
		if _, observed := outcomes[name]; observed {
			continue
		}
		if passed {
			t.Skipf("harness: the case %s skipped, so the fact goes unjudged", name)
		}
		return
	}
	judgeRun(t, id, outcomes)
}

// replayOnStrfry sends the case's steps to a relay of its own, made afresh from a moment from now (replay), each on
// its date, and reads every event the relay serves on the case's date: strfry's outcome of the case.
func replayOnStrfry(t *testing.T, c storeCase) storeOutcome {
	t.Helper()
	relay := Start(t, Options{})
	input, err := c.replay(time.Now().Unix()+1, "harness-replay")
	if err != nil {
		t.Fatal(err)
	}
	var outcome storeOutcome
	for _, step := range input.Steps {
		waitUntil(step.ReceivedAt)
		answer := relay.Publish(t, step.Event)
		outcome.answers = append(outcome.answers, storeAnswer{Accepted: answer.Accepted, Message: answer.Text})
	}
	waitUntil(input.ReadAt)
	served := relay.Read(t, nostr.Filter{})
	if served.Refusal != "" {
		t.Fatalf("strfry refused a read of every event: %q", served.Refusal)
	}
	ids := make([]string, len(served.Events))
	for index, event := range served.Events {
		ids[index] = event.ID
	}
	if outcome.stored, err = (storeCase{input: input}).steps(ids); err != nil {
		t.Fatal(err)
	}
	return outcome
}

func TestWhetherStrfryImportCallsThePlugin(t *testing.T) {
	relay := Start(t, Options{Profile: importProbeProfile()})
	now := time.Now().Unix()
	// The plugin runs for a client, over IPv6: it refuses a reaction, and paces the client's marker kind.
	if answer := relay.Publish(t, signedProbe(t, reaction, now, "a client's reaction")); answer.Accepted {
		t.Fatal("strfry took a client's reaction, which the probe's plugin refuses: the plugin doesn't run")
	}
	marker := markerKind(slices.Index(importProbeSources(), policy.SourceIPv6))
	publishAccepted(t, relay, signedProbe(t, marker, now, "a client's first"))
	if answer := relay.Publish(t, signedProbe(t, marker, now, "a client's second")); answer.Accepted {
		t.Fatal("strfry took a client's second event of its marker kind, which the probe's plugin paces")
	}
	sent, err := importProbeEvents(now)
	if err != nil {
		t.Fatal(err)
	}
	relay.Run(t, importLines(t, sent...), "import")
	ids := make([]string, len(sent))
	for index, event := range sent {
		ids[index] = event.ID
	}
	kept := map[string]bool{}
	for _, event := range relay.Read(t, nostr.Filter{IDs: ids}).Events {
		kept[event.ID] = true
	}
	observed, err := pluginCallOf(sent, kept)
	if err != nil {
		t.Fatal(err)
	}
	judgeRun(t, "import-calls-the-plugin", observed)
}

func TestWhatStrfryDoesWithAnOlderVersion(t *testing.T) {
	judgeStoreFact(t, "older-version")
}

func TestWhenStrfryStopsServingAnExpiredEvent(t *testing.T) {
	judgeStoreFact(t, "expiry")
}

func TestWhetherStrfryDeletesExpiredEventsItself(t *testing.T) {
	relay := Start(t, Options{})
	now := time.Now().Unix()
	expiry := now + 3
	expires := []string{"expiration", strconv.FormatInt(expiry, 10)}
	other := signedProbe(t, 1, now, "expires, written first", expires)
	last := signedProbe(t, 1, now, "expires, written last", expires)
	publishAccepted(t, relay, other, last)
	var lastServed time.Time
	deleted := false
	for deadline := time.Unix(expiry, 0).Add(deletionWait); !deleted && time.Now().Before(deadline); {
		asked := time.Now()
		if deleted = !serves(t, relay, other.ID); !deleted {
			lastServed = asked
			time.Sleep(retryAfter)
		}
	}
	// One sweep deleted the other: it came to the event written last, expired as long, and kept it or not.
	keptTheLast := deleted && serves(t, relay, last.ID)
	judgeRun(t, "expired-deletion", expiredDeletionOf(keptTheLast, deleted, time.Unix(expiry, 0), lastServed))
}

func TestWhatADeletionByAddressTakesDown(t *testing.T) {
	judgeStoreFact(t, "deletion-by-address")
}

func TestWhetherStrfryDeleteFilterDeletesAnAddressAndKeepsItOut(t *testing.T) {
	relay := Start(t, Options{})
	now := time.Now().Unix()
	version := signedProbe(t, 30402, now, "a version of one address", []string{"d", "bike"})
	other := signedProbe(t, 30402, now, "a version of another", []string{"d", "car"})
	publishAccepted(t, relay, version, other)
	filter, err := nostr.Filter{Kinds: []nostr.Kind{30402}, Authors: []string{version.PubKey},
		Tags: map[string][]string{"d": {"bike"}}}.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	relay.Run(t, nil, "delete", "--filter="+string(filter))
	if !serves(t, relay, other.ID) {
		t.Fatal("strfry delete --filter, given one address, deleted another's version")
	}
	deletes, keepsOut := !serves(t, relay, version.ID), false
	if deletes {
		keepsOut = !relay.Publish(t, version).Accepted
	}
	judgeRun(t, "delete-filter-by-address", &filterDelete{Deletes: &deletes, KeepsOut: &keepsOut})
}

func TestWhetherStrfryImportTakesAnEventOlderThanTheWindow(t *testing.T) {
	window, err := renderedSetting("rejectEventsOlderThanSeconds")
	if err != nil {
		t.Fatal(err)
	}
	relay := Start(t, Options{})
	const day = 24 * 60 * 60
	older := signedProbe(t, 1, time.Now().Unix()-window-day, "a day older than the window")
	if answer := relay.Publish(t, older); answer.Accepted {
		t.Fatal("strfry took a client's event dated before its window, which the probe needs it to refuse")
	}
	relay.Run(t, importLines(t, older), "import")
	imported := serves(t, relay, older.ID)
	judgeRun(t, "import-older-than-the-window", &olderImport{Imported: &imported})
}

func TestWhatMaxReqFilterSizeCounts(t *testing.T) {
	relay := Start(t, Options{})
	served := func(filters ...nostr.Filter) bool {
		return relay.Read(t, filters...).Refusal == ""
	}
	most := largest(1, filtersAtMost, func(n int64) bool {
		return served(repeated(nostr.Filter{Kinds: []nostr.Kind{1}}, n)...)
	})
	if most < 1 || most == filtersAtMost {
		t.Fatalf("strfry serves a request of at most %d filters, of the %d the probe sends: the probe can't tell what "+
			"maxReqFilterSize counts", most, filtersAtMost)
	}
	kinds := make([]nostr.Kind, most+1)
	for index := range kinds {
		kinds[index] = nostr.Kind(index)
	}
	counts := "values"
	if served(nostr.Filter{Kinds: kinds}) {
		counts = "filters"
	}
	judgeRun(t, "filters-per-request", &requestFilters{Counts: &counts, Most: &most})
}

func TestWhetherStrfryCapsTheValuesAFilterHolds(t *testing.T) {
	relay := Start(t, Options{})
	served := func(filters ...nostr.Filter) bool {
		return relay.Read(t, filters...).Refusal == ""
	}
	lists := func(bytes int64, letters ...string) nostr.Filter {
		filter := nostr.Filter{Tags: map[string][]string{}}
		for _, letter := range letters {
			filter.Tags[letter] = tagValues(bytes)
		}
		return filter
	}
	most := largest(1, itemsAtMost, func(n int64) bool { return served(lists(n, "t")) })
	if most < 1 {
		t.Fatal("strfry refuses a filter of one value of one byte")
	}
	capped, per, bytes := most < itemsAtMost, "", int64(0)
	if capped {
		bytes = most
		switch half := overHalf(most); {
		case served(lists(half, "t", "d")):
			per = "field"
		case served(lists(half, "t"), lists(half, "t")):
			per = "filter"
		default:
			per = "request"
		}
	}
	judgeRun(t, "filter-items", &filterItems{Capped: &capped, Per: &per, Bytes: &bytes})
}
