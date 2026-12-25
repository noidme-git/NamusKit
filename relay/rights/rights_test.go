package rights_test

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/rights"
)

func TestNewRefusesOptionsItCantWorkWith(t *testing.T) {
	w := newWorld(t, openedAt())
	tests := []struct {
		name string
		edit func(o *rights.Options)
	}{
		{"no case store", func(o *rights.Options) { o.Cases = nil }},
		{"no executor", func(o *rights.Options) { o.Executor = nil }},
		{"no sealed store", func(o *rights.Options) { o.Material = nil }},
		{"no registrations", func(o *rights.Options) { o.Registrations = nil }},
		{"no labels", func(o *rights.Options) { o.Labels = nil }},
		{"no holdings", func(o *rights.Options) { o.Holdings = nil }},
		{"no ban list", func(o *rights.Options) { o.Bans = nil }},
		{"no mailbox", func(o *rights.Options) { o.Mailbox = nil }},
		{"no clock", func(o *rights.Options) { o.Now = nil }},
		{"an export's life below none", func(o *rights.Options) { o.ExportLife = -time.Hour }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			options := w.options()
			test.edit(&options)
			if made, err := rights.New(options); made != nil || !errors.Is(err, rights.ErrOptions) {
				t.Errorf("New = %v, %v; want ErrOptions", made, err)
			}
		})
	}
}

func TestEveryRequestsCaseIsUnderThePrefixNoCaseFromOutsideTakes(t *testing.T) {
	w := newExportWorld(t)
	link, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	vanishing, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay))
	if err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	for _, number := range []cases.TicketNumber{link.Ticket, vanishing} {
		if id := w.cases.get(number).ID; !strings.HasPrefix(id, cases.RightsIDPrefix) || !cases.IsReservedID(id) {
			t.Errorf("a request's case opened under %q; want an ID under cases.RightsIDPrefix, which intake refuses "+
				"a report under", id)
		}
	}
}
