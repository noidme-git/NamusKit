package rights_test

import (
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/rights"
)

func TestNewRefusesOptionsItCantWorkWith(t *testing.T) {
	w := newWorld(t, openedAt())
	table, err := rights.Clocks(nil)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		edit func(o *rights.Options)
		want error
	}{
		{"no case store", func(o *rights.Options) { o.Cases = nil }, rights.ErrOptions},
		{"no executor", func(o *rights.Options) { o.Executor = nil }, rights.ErrOptions},
		{"no sealed store", func(o *rights.Options) { o.Material = nil }, rights.ErrOptions},
		{"no registrations", func(o *rights.Options) { o.Registrations = nil }, rights.ErrOptions},
		{"no labels", func(o *rights.Options) { o.Labels = nil }, rights.ErrOptions},
		{"no ban list", func(o *rights.Options) { o.Bans = nil }, rights.ErrOptions},
		{"no mailbox", func(o *rights.Options) { o.Mailbox = nil }, rights.ErrOptions},
		{"no clock", func(o *rights.Options) { o.Now = nil }, rights.ErrOptions},
		{"an export's life below none", func(o *rights.Options) { o.ExportLife = -time.Hour }, rights.ErrOptions},
		{"clocks with none for rights", func(o *rights.Options) {
			o.Clocks = cases.Table{"report": {ResolveWithin: day}}
		}, rights.ErrPeriod},
		{"a rights clock past the longest period", func(o *rights.Options) {
			o.Clocks = cases.Table{rights.Class: {ResolveWithin: 91 * day}}
		}, rights.ErrPeriod},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			options := w.options(table)
			test.edit(&options)
			if made, err := rights.New(options); made != nil || !errors.Is(err, rights.ErrOptions) ||
				!errors.Is(err, test.want) {
				t.Errorf("New = %v, %v; want ErrOptions, for %v", made, err, test.want)
			}
		})
	}
}
