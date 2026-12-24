package sealed_test

import (
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/sealed"
)

func TestOpenRefusesAScheduleWithoutARetention(t *testing.T) {
	tests := []struct {
		name  string
		kinds []sealed.Kind
	}{
		{"no schedule", nil},
		{"an empty schedule", []sealed.Kind{}},
		{"a kind with no retention", []sealed.Kind{{Name: proof, Class: sealed.Online}}},
		{"a kind with a retention below zero", []sealed.Kind{{Name: proof, Class: sealed.Online, Retention: -day}}},
		{"one kind of two with no retention", []sealed.Kind{
			{Name: proof, Class: sealed.Online, Retention: 30 * day},
			{Name: "contact", Class: sealed.Online},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			o := f.options()
			o.Kinds = test.kinds
			if store, err := sealed.Open(o); !errors.Is(err, sealed.ErrRetention) || store != nil {
				t.Errorf("Open = %v, %v; want no store, ErrRetention", store, err)
			}
		})
	}
}

func TestOpenTakesAnyRetentionAboveZero(t *testing.T) {
	for _, retention := range []time.Duration{time.Second, 180 * day} {
		f := newFixture(t)
		o := f.options()
		o.Kinds = []sealed.Kind{{Name: proof, Class: sealed.Online, Retention: retention}}
		open(t, o)
	}
}
