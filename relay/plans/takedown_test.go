package plans_test

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// A second blob, the SHA-256 of "abc", and the links the two blobs are served at.
const (
	otherBlob = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	otherURL  = "https://cdn.example.org/" + otherBlob + ".jpg"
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
				`{"kind":"seal","ticket":"`+ticket+`","addresses":`+list(sampleAddress)+`,"blobs":`+
					list(sampleBlob)+`}`,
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
		{"a blob's takedown naming another blob", plans.Takedown{Case: reportCase(blob, true),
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
