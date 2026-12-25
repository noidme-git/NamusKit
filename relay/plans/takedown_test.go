package plans_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// A second blob, the SHA-256 of "abc", and the links the two blobs are served at; and a post's ID, the SHA-256 of
// "a".
const (
	otherBlob  = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	otherURL   = "https://cdn.example.org/" + otherBlob + ".jpg"
	heldPostID = "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"
)

// list is values as a JSON list of strings.
func list(values ...string) string {
	return `["` + strings.Join(values, `","`) + `"]`
}

// fullInstance runs every module a plan may need, and labels what its moderators remove and hold.
func fullInstance() plans.Instance {
	return plans.Instance{
		Modules: []plans.Module{plans.ModulePolicy, plans.ModuleSearch, plans.ModuleBlob, plans.ModuleCache,
			plans.ModulePush},
		Labels: plans.Labels{Namespace: sampleSpace, Holds: true},
	}
}

// reportCase is a report about subject, for the reason spam.repeat, by a reporter who left a way to reach them when
// reporter says so.
func reportCase(subject cases.Subject, reporter bool) cases.Case {
	c := cases.Case{ID: "report-1", Kind: cases.Report, Subject: subject, Reason: "spam.repeat",
		Trail: []cases.Step{{State: cases.Received, At: time.Unix(1_800_000_000, 0).UTC()}}}
	if reporter {
		c.Reporter = "sealed:r1"
	}
	return c
}

// reportTicket is reportCase's ticket number.
func reportTicket() string {
	return cases.TicketNumberOf("report-1").String()
}

// photos are the subjects' photos: one no other live event names, and one another does.
func photos() []plans.Photo {
	return []plans.Photo{{Hash: sampleBlob, URLs: []string{sampleURL}},
		{Hash: otherBlob, URLs: []string{otherURL}, NamedElsewhere: true}}
}

func TestTakedownPlansForEachKindOfSubject(t *testing.T) {
	ticket := reportTicket()
	tests := []struct {
		name     string
		takedown plans.Takedown
		want     string
	}{
		{"an event, every version at its address, its author banned",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}, true),
				Author: sampleKey, Address: sampleAddress, Photos: photos(), BanAuthor: true},
			planJSON(ticket, "spam.repeat",
				`{"kind":"deny","bans":[{"type":"event","value":"`+sampleEventID+`"},{"type":"address","value":"`+
					sampleAddress+`"},{"type":"hash","value":"`+sampleBlob+`"},{"type":"key","value":"`+sampleKey+`"}]}`,
				`{"kind":"seal","ticket":"`+ticket+`","events":`+list(sampleEventID)+`,"addresses":`+
					list(sampleAddress)+`,"blobs":`+list(sampleBlob)+`}`,
				`{"kind":"delete-events","events":`+list(sampleEventID)+`,"addresses":`+list(sampleAddress)+`}`,
				`{"kind":"delete-blobs","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"purge-cache","urls":`+list(sampleURL)+`}`,
				`{"kind":"evict","events":`+list(sampleEventID)+`,"addresses":`+list(sampleAddress)+`,"blobs":`+
					list(sampleBlob)+`}`,
				`{"kind":"label","label":"removed","namespace":"`+sampleSpace+`","events":`+list(sampleEventID)+
					`,"addresses":`+list(sampleAddress)+`}`,
				`{"kind":"notify-author","outcome":"removed","keys":`+list(sampleKey)+`}`,
				`{"kind":"notify-reporter","outcome":"removed"}`,
				moveDecided)},
		{"an address held while it was looked at, by a reporter who stays unknown",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectAddress, Value: sampleAddress}, false),
				Photos: photos()[:1], Held: []string{sampleEventID}},
			planJSON(ticket, "spam.repeat",
				`{"kind":"deny","bans":[{"type":"address","value":"`+sampleAddress+`"},{"type":"hash","value":"`+
					sampleBlob+`"}]}`,
				`{"kind":"seal","ticket":"`+ticket+`","events":`+list(sampleEventID)+`,"addresses":`+
					list(sampleAddress)+`,"blobs":`+list(sampleBlob)+`}`,
				`{"kind":"delete-events","addresses":`+list(sampleAddress)+`}`,
				`{"kind":"release","events":`+list(sampleEventID)+`}`,
				`{"kind":"delete-blobs","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"purge-cache","urls":`+list(sampleURL)+`}`,
				`{"kind":"evict","addresses":`+list(sampleAddress)+`,"blobs":`+list(sampleBlob)+`}`,
				`{"kind":"unlabel","label":"held","namespace":"`+sampleSpace+`","events":`+list(sampleEventID)+`}`,
				`{"kind":"label","label":"removed","namespace":"`+sampleSpace+`","addresses":`+list(sampleAddress)+`}`,
				`{"kind":"notify-author","outcome":"removed","keys":`+list(sampleKey)+`}`,
				moveDecided)},
		{"a key, every event it made",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectKey, Value: sampleKey}, true),
				Photos: photos(), BanAuthor: true},
			planJSON(ticket, "spam.repeat",
				`{"kind":"deny","bans":[{"type":"key","value":"`+sampleKey+`"},{"type":"hash","value":"`+
					sampleBlob+`"}]}`,
				`{"kind":"seal","ticket":"`+ticket+`","keys":`+list(sampleKey)+`,"blobs":`+list(sampleBlob)+`}`,
				`{"kind":"delete-events","keys":`+list(sampleKey)+`}`,
				`{"kind":"delete-blobs","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"purge-cache","urls":`+list(sampleURL)+`}`,
				`{"kind":"evict","keys":`+list(sampleKey)+`,"blobs":`+list(sampleBlob)+`}`,
				`{"kind":"label","label":"removed","namespace":"`+sampleSpace+`","keys":`+list(sampleKey)+`}`,
				`{"kind":"notify-author","outcome":"removed","keys":`+list(sampleKey)+`}`,
				`{"kind":"notify-reporter","outcome":"removed"}`,
				moveDecided)},
		{"a blob, though another live event names it",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}, true),
				Author: sampleKey, Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{sampleURL},
					NamedElsewhere: true}}},
			planJSON(ticket, "spam.repeat",
				`{"kind":"deny","bans":[{"type":"hash","value":"`+sampleBlob+`"}]}`,
				`{"kind":"seal","ticket":"`+ticket+`","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"delete-blobs","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"purge-cache","urls":`+list(sampleURL)+`}`,
				`{"kind":"evict","blobs":`+list(sampleBlob)+`}`,
				`{"kind":"notify-author","outcome":"removed","keys":`+list(sampleKey)+`}`,
				`{"kind":"notify-reporter","outcome":"removed"}`,
				moveDecided)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.takedown.Plan(fullInstance())
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			written, err := json.Marshal(plan)
			if err != nil {
				t.Fatalf("Marshal: %v", err)
			}
			if string(written) != test.want {
				t.Errorf("Plan:\n got %s\nwant %s", written, test.want)
			}
		})
	}
}

func TestATakedownSealsEachHeldEventBeforeItReleasesIt(t *testing.T) {
	tests := []struct {
		name     string
		takedown plans.Takedown
		sealed   []string
	}{
		{"a blob's, the post its hold held, which names the blob",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}, true),
				Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{sampleURL}}}, Held: []string{heldPostID}},
			[]string{heldPostID}},
		{"a key's, its events the hold store holds",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectKey, Value: sampleKey}, true),
				Held: []string{heldPostID, sampleEventID}},
			[]string{heldPostID, sampleEventID}},
		{"an event's, held with another version at its address, the event named once",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}, true),
				Address: sampleAddress, Held: []string{sampleEventID, heldPostID}},
			[]string{sampleEventID, heldPostID}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.takedown.Plan(fullInstance())
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			seal := slices.IndexFunc(plan.Steps, func(s plans.Step) bool { return s.Kind == plans.KindSeal })
			release := slices.IndexFunc(plan.Steps, func(s plans.Step) bool { return s.Kind == plans.KindRelease })
			if seal < 0 || release < seal {
				t.Fatalf("steps = %+v; want a seal, then a release", plan.Steps)
			}
			if got := plan.Steps[seal].Events; !slices.Equal(got, test.sealed) {
				t.Errorf("the seal names events %q, want %q: the hold store keeps a held event's only copy, which "+
					"the release drops", got, test.sealed)
			}
		})
	}
}

func TestTakedownRefusals(t *testing.T) {
	event := cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}
	address := cases.Subject{Type: cases.SubjectAddress, Value: sampleAddress}
	blob := cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}
	withCase := func(change func(*cases.Case)) plans.Takedown {
		c := reportCase(event, true)
		change(&c)
		return plans.Takedown{Case: c}
	}
	tests := []struct {
		name     string
		takedown plans.Takedown
		instance plans.Instance
		want     error
	}{
		{"a case with no ID", withCase(func(c *cases.Case) { c.ID = "" }), fullInstance(), plans.ErrNoID},
		{"a case about nothing", withCase(func(c *cases.Case) { c.Subject = cases.Subject{} }), fullInstance(),
			plans.ErrSubject},
		{"a subject that isn't of its type", withCase(func(c *cases.Case) {
			c.Subject = cases.Subject{Type: cases.SubjectEvent, Value: sampleAddress}
		}), fullInstance(), plans.ErrSubject},
		{"a reason the ban list can't write", withCase(func(c *cases.Case) { c.Reason = "Spam Repeat" }),
			fullInstance(), plans.ErrWhy},
		{"a case with no reason", withCase(func(c *cases.Case) { c.Reason = "" }), fullInstance(), plans.ErrWhy},
		{"an address for an address", plans.Takedown{Case: reportCase(address, true), Address: sampleAddress},
			fullInstance(), plans.ErrAddress},
		{"an address no event has", plans.Takedown{Case: reportCase(event, true), Address: "1:" + sampleKey + ":"},
			fullInstance(), plans.ErrAddress},
		{"an author who isn't the address's", plans.Takedown{Case: reportCase(address, true), Author: otherBlob},
			fullInstance(), plans.ErrAuthor},
		{"an author who isn't the event's address's", plans.Takedown{Case: reportCase(event, true),
			Author: otherBlob, Address: sampleAddress}, fullInstance(), plans.ErrAuthor},
		{"an author who isn't a key", plans.Takedown{Case: reportCase(event, true), Author: "alice"},
			fullInstance(), plans.ErrAuthor},
		{"a ban of an author no one knows", plans.Takedown{Case: reportCase(event, true), BanAuthor: true},
			fullInstance(), plans.ErrNoAuthor},
		{"a photo given twice", plans.Takedown{Case: reportCase(event, true),
			Photos: []plans.Photo{{Hash: sampleBlob}, {Hash: sampleBlob}}}, fullInstance(), plans.ErrPhoto},
		{"a blob's takedown naming another blob its hold didn't quarantine", plans.Takedown{Case: reportCase(blob, true),
			Photos: []plans.Photo{{Hash: otherBlob}}}, fullInstance(), plans.ErrPhoto},
		{"a photo's hash that isn't one", plans.Takedown{Case: reportCase(event, true),
			Photos: []plans.Photo{{Hash: "photo.jpg"}}}, fullInstance(), plans.ErrValue},
		{"a photo's link that isn't one", plans.Takedown{Case: reportCase(event, true),
			Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{"photo.jpg"}}}}, fullInstance(), plans.ErrValue},
		{"a held event's ID that isn't one", plans.Takedown{Case: reportCase(event, true), Held: []string{"x"}},
			fullInstance(), plans.ErrValue},
		{"a module plans don't know", plans.Takedown{Case: reportCase(event, true)},
			plans.Instance{Modules: []plans.Module{"mail"}}, plans.ErrModule},
		{"a namespace that isn't one", plans.Takedown{Case: reportCase(event, true)},
			plans.Instance{Labels: plans.Labels{Namespace: "a b"}}, plans.ErrNamespace},
		{"labels on holds with no namespace", plans.Takedown{Case: reportCase(event, true)},
			plans.Instance{Labels: plans.Labels{Holds: true}}, plans.ErrNamespace},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.takedown.Plan(test.instance)
			if !errors.Is(err, test.want) {
				t.Errorf("Plan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}

func TestATakedownStepForAModuleTheInstanceDoesntRunIsSkipped(t *testing.T) {
	takedown := plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectAddress, Value: sampleAddress}, true),
		Photos: photos(), Held: []string{sampleEventID}}
	without := func(module plans.Module) plans.Instance {
		in := fullInstance()
		in.Modules = slices.DeleteFunc(in.Modules, func(m plans.Module) bool { return m == module })
		return in
	}
	everyStep := []plans.Kind{plans.KindDeny, plans.KindSeal, plans.KindDeleteEvents, plans.KindRelease,
		plans.KindDeleteBlobs, plans.KindPurgeCache, plans.KindEvict, plans.KindUnlabel, plans.KindLabel,
		plans.KindNotifyAuthor, plans.KindNotifyReporter, plans.KindMove}
	except := func(left ...plans.Kind) []plans.Kind {
		return slices.DeleteFunc(slices.Clone(everyStep), func(k plans.Kind) bool { return slices.Contains(left, k) })
	}
	tests := []struct {
		name     string
		instance plans.Instance
		want     []plans.Kind
	}{
		{"every module", fullInstance(), everyStep},
		{"no search", without(plans.ModuleSearch), except(plans.KindEvict)},
		{"no blob server", without(plans.ModuleBlob), except(plans.KindDeleteBlobs)},
		{"no cache", without(plans.ModuleCache), except(plans.KindPurgeCache)},
		{"no write policy", without(plans.ModulePolicy), except(plans.KindRelease)},
		{"no module but the relay and moderation, and no labels", plans.Instance{},
			[]plans.Kind{plans.KindDeny, plans.KindSeal, plans.KindDeleteEvents, plans.KindNotifyAuthor,
				plans.KindNotifyReporter, plans.KindMove}},
	}
	full, err := takedown.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := takedown.Plan(test.instance)
			if err != nil {
				t.Fatalf("Plan: %v, want a plan that skips the steps the instance can't run", err)
			}
			var kinds []plans.Kind
			for index, step := range plan.Steps {
				kinds = append(kinds, step.Kind)
				at := slices.IndexFunc(full.Steps, func(s plans.Step) bool { return s.Kind == step.Kind })
				if at < 0 {
					t.Errorf("step %d = %+v; every module's plan has no step of its kind", index, step)
					continue
				}
				want := full.Steps[at]
				if want.Kind == plans.KindSeal && !slices.Contains(test.instance.Modules, plans.ModuleBlob) {
					want.Blobs = nil
				}
				if !reflect.DeepEqual(step, want) {
					t.Errorf("step %d = %+v\nwant     %+v: a step the instance runs is as every module's plan has it, "+
						"but for a blob, whose bytes only a blob server keeps", index, step, want)
				}
			}
			if !slices.Equal(kinds, test.want) {
				t.Errorf("kinds = %v\nwant    %v", kinds, test.want)
			}
		})
	}
}

func TestAStepLeftNamingNothingTheInstanceKeepsIsSkipped(t *testing.T) {
	noBlobServer := vanishInstance()
	noBlobServer.Modules = []plans.Module{plans.ModulePolicy, plans.ModuleSearch, plans.ModulePush}
	request := vanishRequest(t, thisRelay)
	key := request.PubKey
	address := "30402:" + key + ":desk-2"
	keptBlob := plans.KeptCase{Case: cases.Case{ID: "report-7", Kind: cases.Report, Reason: "fraud",
		Subject: cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}}}
	keptAddress := plans.KeptCase{Case: cases.Case{ID: "report-9", Kind: cases.Report, Reason: "fraud",
		Subject: cases.Subject{Type: cases.SubjectAddress, Value: address}}, Blobs: []string{otherBlob}}
	tests := []struct {
		name    string
		planner interface {
			Plan(plans.Instance) (plans.Plan, error)
		}
		want []plans.Step
	}{
		{"a blob's takedown seals nothing",
			plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}, true),
				Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{sampleURL}}}},
			nil},
		{"a vanishing seals a kept case's address, and nothing for its blobs",
			plans.Vanish{Case: rightsCase(key), Request: request, Keep: []plans.KeptCase{keptBlob, keptAddress}},
			[]plans.Step{{Kind: plans.KindSeal, Ticket: cases.TicketNumberOf("report-9").String(),
				Addresses: []string{address}}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.planner.Plan(noBlobServer)
			if err != nil {
				t.Fatalf("Plan: %v, want a plan that skips what only a blob server keeps", err)
			}
			var seals []plans.Step
			for _, step := range plan.Steps {
				if step.Kind == plans.KindSeal {
					seals = append(seals, step)
				}
			}
			if !reflect.DeepEqual(seals, test.want) {
				t.Errorf("seals = %+v\nwant    %+v: with no blob server, there are no blob's bytes to seal",
					seals, test.want)
			}
		})
	}
}

func TestATakedownBehindACacheNeedsTheLinksOfEveryPhotoThatGoes(t *testing.T) {
	unlinked := []plans.Photo{{Hash: sampleBlob}, {Hash: otherBlob, NamedElsewhere: true}}
	takedown := plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}, true),
		Photos: unlinked}
	if plan, err := takedown.Plan(fullInstance()); !errors.Is(err, plans.ErrNoLink) {
		t.Errorf("Plan = %+v, %v; want %v: the cache would go on serving the photo", plan, err, plans.ErrNoLink)
	}
	blob := plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}, true)}
	if plan, err := blob.Plan(fullInstance()); !errors.Is(err, plans.ErrNoLink) {
		t.Errorf("Plan = %+v, %v; want %v for a blob's takedown with no links", plan, err, plans.ErrNoLink)
	}
	in := fullInstance()
	in.Modules = slices.DeleteFunc(in.Modules, func(m plans.Module) bool { return m == plans.ModuleCache })
	for _, takedown := range []plans.Takedown{takedown, blob} {
		if _, err := takedown.Plan(in); err != nil {
			t.Errorf("Plan: %v; want a plan, since nothing caches the photo", err)
		}
	}
}
