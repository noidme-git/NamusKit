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
	want := `{"cid":"R-HXPY-SYS5-60XV","t":"decision.test","to":{"pass":"-_-_cA"}}`
	if push.Op != "push" || string(fields) != want {
		t.Errorf("op %q, fields %s\nwant op \"push\", fields %s: the page's template, the pass as the push relay "+
			"reads one, the case's ticket as the collapse ID, and no word of the decision", push.Op, fields, want)
	}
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
