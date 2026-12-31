package rights_test

import (
	"context"
	"errors"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
)

// The two devices of the vanishing key, as the relay keys a device's ID (bans.DeviceValue).
const (
	firstDevice  = "1111111111111111111111111111111111111111111111111111111111111111"
	secondDevice = "2222222222222222222222222222222222222222222222222222222222222222"
)

// The blobs on the blob server, by hash.
const (
	alicesPhoto   = "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
	sharedPhoto   = "5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a"
	bobsPhoto     = "b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0"
	alicesNewShot = "a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2"
)

// vanishedAt is when alice asks to vanish: the request's created_at.
func vanishedAt() time.Time {
	return openedAt()
}

// vanishRequest is alice's request to vanish (NIP-62), naming the relays given, dated vanishedAt.
func vanishRequest(t *testing.T, relays ...string) nostr.Event {
	t.Helper()
	var tags [][]string
	for _, relay := range relays {
		tags = append(tags, []string{"relay", relay})
	}
	return signed(t, "alice", nostr.Event{CreatedAt: vanishedAt().Unix(), Kind: 62, Tags: tags})
}

// relayWorld is a world a minute after alice asked to vanish: alice's and bob's events, a gift wrap to each, their
// blobs, their first-seen rows and quotas, search and push passes, alice's two devices, and the cases about alice.
type relayWorld struct {
	*world
	note, listing, sameSecond, afterwards, wrapToAlice, wrapToBob, bobsNote nostr.Event
	openReport, closedReport, closedOrder, earlierRequest, aboutBob         cases.Case
}

func newRelayWorld(t *testing.T) *relayWorld {
	t.Helper()
	w := &relayWorld{world: newWorld(t, vanishedAt().Add(-24*time.Hour))}
	alice, bob := keyOf("alice"), keyOf("bob")
	before := vanishedAt().Unix()
	w.note = signed(t, "alice", nostr.Event{CreatedAt: before - 100, Kind: 1, Content: "hello"})
	w.listing = signed(t, "alice", nostr.Event{CreatedAt: before - 50, Kind: 30402, Tags: [][]string{{"d", "bike"}}})
	w.sameSecond = signed(t, "alice", nostr.Event{CreatedAt: before, Kind: 1, Content: "last words"})
	w.afterwards = signed(t, "alice", nostr.Event{CreatedAt: before + 30, Kind: 1, Content: "back again"})
	w.wrapToAlice = signed(t, "a wrap's own key", nostr.Event{CreatedAt: before - 10, Kind: 1059,
		Tags: [][]string{{"p", alice}}})
	w.wrapToBob = signed(t, "a wrap's own key", nostr.Event{CreatedAt: before - 10, Kind: 1059,
		Tags: [][]string{{"p", bob}}})
	w.bobsNote = signed(t, "bob", nostr.Event{CreatedAt: before - 100, Kind: 1, Content: "hi"})
	w.relay.events = []nostr.Event{w.note, w.listing, w.sameSecond, w.afterwards, w.wrapToAlice, w.wrapToBob,
		w.bobsNote}
	w.relay.blobs = map[string][]upload{
		alicesPhoto:   {{alice, vanishedAt().Add(-40 * time.Second)}},
		sharedPhoto:   {{alice, vanishedAt().Add(-40 * time.Second)}, {bob, vanishedAt().Add(-30 * time.Second)}},
		bobsPhoto:     {{bob, vanishedAt().Add(-30 * time.Second)}},
		alicesNewShot: {{alice, vanishedAt().Add(20 * time.Second)}},
	}
	w.relay.firstSeen = map[string]time.Time{alice: vanishedAt().Add(-1000 * time.Hour),
		bob: vanishedAt().Add(-2000 * time.Hour)}
	w.relay.quotas = map[string]int{alice: 3, bob: 1}
	w.relay.search = map[string]bool{alice: true, bob: true}
	w.relay.passes = map[string]bool{alice: true, bob: true}
	w.registrations.devices[alice] = []string{firstDevice, secondDevice}
	w.registrations.last[alice] = vanishedAt().Add(-5 * time.Second)

	address := "30402:" + alice + ":bike"
	w.openReport = w.cases.put(t, cases.Case{ID: "report-9", Kind: cases.Report, Reason: "fraud",
		Subject: cases.Subject{Type: cases.SubjectAddress, Value: address}, Reporter: "contact-7"}, cases.Acknowledged)
	w.closedReport = w.cases.put(t, cases.Case{ID: "report-3", Kind: cases.Report, Reason: "spam",
		Subject: cases.Subject{Type: cases.SubjectEvent, Value: w.note.ID}},
		cases.Acknowledged, cases.Decided, cases.Closed)
	w.cases.trace(cases.TicketNumberOf("report-3"), alice)
	w.closedOrder = w.cases.put(t, cases.Case{ID: "order-1", Kind: cases.Order,
		Subject: cases.Subject{Type: cases.SubjectKey, Value: alice}}, cases.Acknowledged, cases.Decided, cases.Closed)
	w.earlierRequest = w.cases.put(t, cases.Case{ID: "rights/earlier", Kind: cases.Rights, Reason: "rights.export",
		Subject: cases.Subject{Type: cases.SubjectKey, Value: alice}}, cases.Acknowledged)
	w.aboutBob = w.cases.put(t, cases.Case{ID: "report-5", Kind: cases.Report, Reason: "spam",
		Subject: cases.Subject{Type: cases.SubjectKey, Value: bob}}, cases.Acknowledged)
	w.cases.trace(cases.TicketNumberOf("report-5"), alice)
	w.clock.Advance(24*time.Hour + time.Minute)
	return w
}

func TestAVanishingRemovesEverythingTheKeyLeftAndKeepsItsRecord(t *testing.T) {
	w := newRelayWorld(t)
	alice, bob := keyOf("alice"), keyOf("bob")
	request := vanishRequest(t, thisRelay)
	number, err := w.rights.Vanish(context.Background(), request)
	if err != nil {
		t.Fatalf("Vanish: %v", err)
	}

	for _, gone := range []struct {
		name  string
		event nostr.Event
	}{
		{"alice's note", w.note}, {"alice's listing", w.listing}, {"alice's note of the request's second",
			w.sameSecond}, {"the gift wrap to alice", w.wrapToAlice},
	} {
		if w.relay.holds(gone.event.ID) {
			t.Errorf("the relay still holds %s; want it deleted", gone.name)
		}
	}
	for _, kept := range []struct {
		name  string
		event nostr.Event
	}{
		{"bob's note", w.bobsNote}, {"the gift wrap to bob", w.wrapToBob},
		{"alice's note dated after the request", w.afterwards},
	} {
		if !w.relay.holds(kept.event.ID) {
			t.Errorf("the relay lost %s; want it kept", kept.name)
		}
	}
	var blobs []string
	for hash := range w.relay.blobs {
		blobs = append(blobs, hash)
	}
	slices.Sort(blobs)
	if want := []string{sharedPhoto, alicesNewShot, bobsPhoto}; !slices.Equal(blobs, sortedCopy(want)) {
		t.Errorf("the blob server keeps %v; want alice's photo gone, the one bob owns too kept, and the one she "+
			"uploaded after the request kept", blobs)
	}
	if owners := w.relay.blobs[sharedPhoto]; len(owners) != 1 || owners[0].key != bob {
		t.Errorf("the shared photo's owners are %v; want bob alone", owners)
	}
	if _, seen := w.relay.firstSeen[alice]; seen || w.relay.quotas[alice] != 0 {
		t.Errorf("the policy keeps alice's first-seen row or quota; want both forgotten")
	}
	if _, seen := w.relay.firstSeen[bob]; !seen || w.relay.quotas[bob] != 1 {
		t.Errorf("the policy lost bob's first-seen row or quota; want both kept")
	}
	if w.relay.search[alice] || w.relay.passes[alice] {
		t.Errorf("search or the push relay keeps alice; want her evicted and her passes forgotten")
	}
	if !w.relay.search[bob] || !w.relay.passes[bob] {
		t.Errorf("search or the push relay lost bob; want him kept")
	}

	requestCase := w.cases.get(number)
	if requestCase.Kind != cases.Rights || requestCase.State() != cases.Decided ||
		requestCase.Subject != (cases.Subject{Type: cases.SubjectKey, Value: alice}) {
		t.Errorf("the request's case is %+v; want a rights case about alice, decided", requestCase)
	}
	if requestCase.Class != rights.Class || !requestCase.Due.Resolve.Equal(requestCase.Opened().Add(30*day)) {
		t.Errorf("the request's case runs on class %q, due to be resolved %v; want the rights class, due 30 days "+
			"after it opened", requestCase.Class, requestCase.Due.Resolve)
	}
	records := w.material.ofKind(rights.RegistrationRecord)
	if len(records) != 1 {
		t.Fatalf("the sealed store keeps %d registration records; want 1", len(records))
	}
	want := `{"v":1,"key":"` + alice + `","devices":["` + firstDevice + `","` + secondDevice + `"],"first":` +
		strconv.FormatInt(vanishedAt().Add(-1000*time.Hour).Unix(), 10) + `,"last":` +
		strconv.FormatInt(vanishedAt().Add(-5*time.Second).Unix(), 10) + `,"cases":["` +
		ticket("report-9") + `","` + ticket("report-3") + `","` + ticket("order-1") + `","` +
		ticket("rights/earlier") + `"],"vanished":` + strconv.FormatInt(vanishedAt().Unix(), 10) + `}`
	if string(records[0]) != want {
		t.Errorf("the registration record is\n %s\nwant\n %s\n(kept before the deletions forgot the first-seen row)",
			records[0], want)
	}
	if !slices.Equal(requestCase.Evidence, []cases.SealedRef{"ref-1"}) {
		t.Errorf("the request's case holds evidence %v; want the record's reference", requestCase.Evidence)
	}
}

func TestAVanishingSealsWhatOpenCasesAndOrdersHoldBeforeItDeletes(t *testing.T) {
	w := newRelayWorld(t)
	if _, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay)); err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	if got := w.relay.sealed[ticket("report-9")]; !slices.Equal(got, []string{w.listing.ID}) {
		t.Errorf("sealed for the open report about alice's listing: %v; want the listing", got)
	}
	if got := w.relay.sealed[ticket("order-1")]; !slices.Equal(got,
		[]string{w.note.ID, w.listing.ID, w.sameSecond.ID, w.afterwards.ID, w.wrapToAlice.ID}) {
		t.Errorf("sealed for the order about alice, closed: %v; want every event of hers and the gift wrap to her", got)
	}
	if got, want := sortedCopy(w.relay.sealedBlobs[ticket("order-1")]),
		sortedCopy([]string{alicesPhoto, sharedPhoto, alicesNewShot}); !slices.Equal(got, want) {
		t.Errorf("blobs sealed for the order about alice: %v; want every blob she owns, %v", got, want)
	}
	if got, sealed := w.relay.sealedBlobs[ticket("report-9")]; sealed {
		t.Errorf("blobs sealed for the open report about alice's listing: %v; want none: none is traced to it", got)
	}
	for _, notKept := range []string{"report-3", "rights/earlier", "report-5"} {
		if got, sealed := w.relay.sealed[ticket(notKept)]; sealed {
			t.Errorf("sealed for %s: %v; want nothing: a closed report, a rights request and a case about bob "+
				"keep nothing of alice's", notKept, got)
		}
		if got, sealed := w.relay.sealedBlobs[ticket(notKept)]; sealed {
			t.Errorf("blobs sealed for %s: %v; want none", notKept, got)
		}
	}
}

func TestAVanishingSealsAKeptCasesHeldEventsAndPhotosBeforeTheyGo(t *testing.T) {
	w := newRelayWorld(t)
	alice := keyOf("alice")
	// A report about alice's lamp, which a hold took off the relay into the hold store; the case store traces the
	// photo it names to the case. The hold store keeps an event of bob's for the case too, which isn't alice's.
	lamp := signed(t, "alice", nostr.Event{CreatedAt: vanishedAt().Unix() - 70, Kind: 30402,
		Tags: [][]string{{"d", "lamp"}, {"imeta", "x " + alicesPhoto}}})
	bobsLamp := signed(t, "bob", nostr.Event{CreatedAt: vanishedAt().Unix() - 60, Kind: 1,
		Tags: [][]string{{"a", "30402:" + alice + ":lamp"}}, Content: "the same lamp"})
	held := w.cases.put(t, cases.Case{ID: "report-12", Kind: cases.Report, Reason: "fraud",
		Subject: cases.Subject{Type: cases.SubjectAddress, Value: "30402:" + alice + ":lamp"}},
		cases.Acknowledged, cases.Held)
	number := cases.TicketNumberOf(held.ID)
	w.relay.hold(lamp, number)
	w.relay.hold(bobsLamp, number)
	w.cases.traceBlob(number, alicesPhoto)

	if _, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay)); err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	if got := w.relay.sealed[number.String()]; !slices.Equal(got, []string{lamp.ID}) {
		t.Errorf("sealed for the held report about alice's lamp: %v; want her listing, which the hold store held "+
			"for it", got)
	}
	if got := w.relay.sealedBlobs[number.String()]; !slices.Equal(got, []string{alicesPhoto}) {
		t.Errorf("blobs sealed for the held report about alice's lamp: %v; want the photo traced to it", got)
	}
	if w.relay.isHeld(lamp.ID) {
		t.Errorf("the hold store still holds alice's listing; want the vanishing to make the policy forget it")
	}
	if !w.relay.isHeld(bobsLamp.ID) {
		t.Errorf("the hold store lost bob's event; want it kept: it isn't alice's")
	}
	if _, kept := w.relay.blobs[alicesPhoto]; kept {
		t.Errorf("the blob server keeps alice's photo; want it gone, sealed first")
	}
}

func TestAVanishingStopsWhenWhatAKeptCaseHoldsCantBeRead(t *testing.T) {
	// One answer fails at a time: the world keeps the order about alice, so Owned is asked first, and its failure
	// would stop the vanishing before Held's or Blobs' could.
	for _, method := range []string{"Held", "Blobs", "Owned"} {
		t.Run(method, func(t *testing.T) {
			w := newRelayWorld(t)
			request := vanishRequest(t, thisRelay)
			w.holdings.failing = method
			if _, err := w.rights.Vanish(context.Background(), request); !errors.Is(err, errHoldingsDown) {
				t.Fatalf("Vanish while Holdings' %s fails: %v; want its error", method, err)
			}
			if len(w.relay.plansRun()) != 0 {
				t.Errorf("a plan ran without what %s answers; want none, so nothing goes unsealed", method)
			}
			w.holdings.failing = ""
			if _, err := w.rights.Vanish(context.Background(), request); err != nil {
				t.Fatalf("Vanish taken again: %v", err)
			}
			if got, want := sortedCopy(w.relay.sealedBlobs[ticket("order-1")]),
				sortedCopy([]string{alicesPhoto, sharedPhoto, alicesNewShot}); !slices.Equal(got, want) {
				t.Errorf("blobs the request taken again sealed for the order about alice: %v; want every blob she "+
					"owns, %v", got, want)
			}
		})
	}
}

func TestAVanishingRefusesWhatAKeptCaseHoldsThatIsntAValue(t *testing.T) {
	w := newRelayWorld(t)
	w.cases.traceBlob(cases.TicketNumberOf("report-9"), "listing.jpg")
	if _, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay)); !errors.Is(err, plans.ErrValue) {
		t.Errorf("Vanish with a blob traced to a kept case that isn't a hash: %v; want plans.ErrValue", err)
	}
	if len(w.relay.plansRun()) != 0 {
		t.Errorf("a plan ran with a value that isn't one; want none")
	}
}

func TestARequestToVanishTakenAgainRunsNothingMore(t *testing.T) {
	w := newRelayWorld(t)
	request := vanishRequest(t, thisRelay)
	first, err := w.rights.Vanish(context.Background(), request)
	if err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	w.clock.Advance(time.Hour)
	again, err := w.rights.Vanish(context.Background(), request)
	if err != nil || again != first {
		t.Errorf("Vanish again = %v, %v; want the same case, %v", again, err, first)
	}
	if runs := len(w.relay.plansRun()); runs != 1 {
		t.Errorf("plans run: %d; want 1: a decided request is done", runs)
	}
	if records := len(w.material.ofKind(rights.RegistrationRecord)); records != 1 {
		t.Errorf("registration records: %d; want 1", records)
	}
}

// TestARequestToVanishTakenTwiceAtOnceIsCarriedOutOnce: a request taken again while it's being carried out, as by the
// relay's follower and a member of staff at once, is carried out once, and each finds it so: the one whose plan the
// other's decision overtook runs nothing of it.
func TestARequestToVanishTakenTwiceAtOnceIsCarriedOutOnce(t *testing.T) {
	w := newRelayWorld(t)
	request := vanishRequest(t, thisRelay)
	var other cases.TicketNumber
	w.relay.meanwhile = func() {
		var err error
		if other, err = w.rights.Vanish(context.Background(), request); err != nil {
			t.Errorf("Vanish taken beside it: %v", err)
		}
	}
	number, err := w.rights.Vanish(context.Background(), request)
	if err != nil || number != other {
		t.Errorf("Vanish = %v, %v; want the case the other taking decided, %v", number, err, other)
	}
	if runs := len(w.relay.plansRun()); runs != 1 {
		t.Errorf("plans run: %d; want 1", runs)
	}
	if state := w.cases.get(number).State(); state != cases.Decided {
		t.Errorf("the request's case stands %s, want decided", state)
	}
}

func TestARequestToVanishIsCheckedBeforeAnythingIsOpenedOrKept(t *testing.T) {
	tampered := func(t *testing.T) nostr.Event {
		request := vanishRequest(t, thisRelay)
		request.CreatedAt++
		return request
	}
	tests := []struct {
		name    string
		request func(t *testing.T) nostr.Event
		want    error
	}{
		{"a request for another relay", func(t *testing.T) nostr.Event {
			return vanishRequest(t, "wss://other.example.net")
		}, plans.ErrNotThisRelay},
		{"a request someone changed", tampered, plans.ErrUnsigned},
		{"an event that isn't a request to vanish", func(t *testing.T) nostr.Event {
			return signed(t, "alice", nostr.Event{CreatedAt: vanishedAt().Unix(), Kind: 1,
				Tags: [][]string{{"relay", thisRelay}}})
		}, plans.ErrNotVanish},
		{"a request dated where a plan can't hold it", func(t *testing.T) nostr.Event {
			return signed(t, "alice", nostr.Event{CreatedAt: 0, Kind: 62, Tags: [][]string{{"relay", thisRelay}}})
		}, plans.ErrDate},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newRelayWorld(t)
			casesBefore := len(w.cases.order)
			_, err := w.rights.Vanish(context.Background(), test.request(t))
			if !errors.Is(err, test.want) {
				t.Errorf("Vanish: %v; want %v", err, test.want)
			}
			if len(w.cases.order) != casesBefore || len(w.material.ofKind(rights.RegistrationRecord)) != 0 ||
				len(w.relay.plansRun()) != 0 {
				t.Errorf("a refused request opened a case, kept a record or ran a plan")
			}
		})
	}
}

func TestAVanishingWhoseTicketNumberAnotherCaseHoldsIsRefused(t *testing.T) {
	w := newRelayWorld(t)
	request := vanishRequest(t, thisRelay)
	w.cases.put(t, cases.Case{ID: "rights/vanish/" + request.ID, Kind: cases.Report, Reason: "spam",
		Subject: cases.Subject{Type: cases.SubjectKey, Value: keyOf("alice")}})
	if _, err := w.rights.Vanish(context.Background(), request); !errors.Is(err, rights.ErrTaken) {
		t.Errorf("Vanish: %v; want ErrTaken", err)
	}
	if len(w.relay.plansRun()) != 0 {
		t.Errorf("a plan ran for a request whose case another holds")
	}
}

func TestAVanishingStopsWhenItsRecordCantBeKept(t *testing.T) {
	w := newRelayWorld(t)
	w.material.failing = true
	casesBefore := len(w.cases.order)
	if _, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay)); err == nil {
		t.Fatalf("Vanish with a sealed store that fails: no error; want the store's")
	}
	if len(w.cases.order) != casesBefore || len(w.relay.plansRun()) != 0 {
		t.Errorf("a vanishing with no record opened its case or ran its plan; want neither, so it's taken again")
	}
}

// ticket is the ticket number of the case whose raw ID is id, as text.
func ticket(id string) string {
	return cases.TicketNumberOf(id).String()
}

// sortedCopy is a sorted copy of values.
func sortedCopy(values []string) []string {
	sorted := slices.Clone(values)
	slices.Sort(sorted)
	return sorted
}
