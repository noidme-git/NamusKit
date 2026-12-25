package main

import (
	"bytes"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The document lists NIPs 1, 11, 45 and 50, the limits the relay keeps, and how it ranks, from the profile and the
// instance's account of the relay: testdata/nip11.json, written by hand.
func TestTheInformationDocumentSaysWhatTheRelayServesAndHowItRanks(t *testing.T) {
	g, err := newTestOpener(testFiles(t), testkit.NewManualClock(start)).load(readTestdata(t, "search.json"))
	if err != nil {
		t.Fatal(err)
	}
	if want := bytes.TrimSpace(readTestdata(t, "nip11.json")); !bytes.Equal(g.information, want) {
		t.Errorf("the document is\n%s\nwant\n%s", g.information, want)
	}
}

func TestAnInstanceThatSaysNothingOfItsRelayGivesNoName(t *testing.T) {
	o := newTestOpener(testFiles(t), testkit.NewManualClock(start))
	o.about = nil
	g, err := o.load(readTestdata(t, "search.json"))
	if err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{`"name"`, `"description"`, `"contact"`} {
		if bytes.Contains(g.information, []byte(key)) {
			t.Errorf("the document gives %s: %s", key, g.information)
		}
	}
	if !bytes.Contains(g.information, []byte(`"supported_nips":[1,11,45,50]`)) {
		t.Errorf("the document lists no NIPs: %s", g.information)
	}
}
