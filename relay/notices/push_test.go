package notices_test

import (
	"encoding/json"
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/notices"
)

func TestDecisionPushNamesTheTemplateAndCarriesThePass(t *testing.T) {
	n := newNotices(t, newPeople(), withDecisionTemplate(decisionTemplate))
	push, err := n.DecisionPush(acknowledged(), pass)
	if err != nil {
		t.Fatal(err)
	}
	fields, err := json.Marshal(push.Fields)
	if err != nil {
		t.Fatal(err)
	}
	// The collapse ID is the first 16 bytes of HMAC-SHA-256 of the ticket number under the pass, worked out with
	// Python's hmac and OpenSSL, which agree.
	want := `{"cid":"532a06acbc651e251beb61fe9c68aa62","t":"decision.test","to":{"pass":"-_-_cA"}}`
	if push.Op != "push" || string(fields) != want {
		t.Errorf("op %q, fields %s\nwant op \"push\", fields %s: the page's template, the pass as the push relay "+
			"reads one, a collapse ID made from the ticket under the pass, and no word of the decision", push.Op,
			fields, want)
	}
}

func TestDecisionPushCollapseID(t *testing.T) {
	n := newNotices(t, newPeople(), withDecisionTemplate(decisionTemplate))
	first := collapseID(t, n, acknowledged(), pass)
	if first == ticket {
		t.Fatalf("collapse ID %q is the ticket number, which the reporter works out from their report, so the "+
			"device's push provider could match the author's device with it", first)
	}
	another := acknowledged()
	another.ID = "report-2"
	tests := []struct {
		name string
		c    cases.Case
		pass []byte
		same bool
	}{
		{"the same case through the same pass, as a step run again asks", acknowledged(), pass, true},
		{"the same case further on, as a newer decision on it asks", held(), pass, true},
		{"another case through the same pass", another, pass, false},
		{"the same case through another pass, which a reporter without the pass can't tell apart",
			acknowledged(), []byte{0x01, 0x02, 0x03, 0x04}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := collapseID(t, n, test.c, test.pass); (got == first) != test.same {
				t.Errorf("collapse ID %q beside %q: same %v, want %v", got, first, got == first, test.same)
			}
		})
	}
}

// collapseID is the collapse ID the decision push n makes for c through pass asks for.
func collapseID(t *testing.T, n *notices.Notices, c cases.Case, pass []byte) string {
	t.Helper()
	push, err := n.DecisionPush(c, pass)
	if err != nil {
		t.Fatal(err)
	}
	id, isText := push.Fields["cid"].(string)
	if !isText {
		t.Fatalf("collapse ID %#v, want text", push.Fields["cid"])
	}
	return id
}

func TestDecisionPushRefusals(t *testing.T) {
	operator := newPeople().operator
	noID := acknowledged()
	noID.ID = ""
	tests := []struct {
		name    string
		options notices.Options
		c       cases.Case
		pass    []byte
		want    error
	}{
		{"a page that names no decision template", englishOnly(), acknowledged(), pass, notices.ErrPush},
		{"no pass to push through", withDecisionTemplate(decisionTemplate), acknowledged(), nil, notices.ErrPush},
		{"an empty pass", withDecisionTemplate(decisionTemplate), acknowledged(), []byte{}, notices.ErrPush},
		{"a case with no ID", withDecisionTemplate(decisionTemplate), noID, pass, notices.ErrCase},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			n, err := notices.New(operator, test.options)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := n.DecisionPush(test.c, test.pass); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
