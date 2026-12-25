package quota_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestNewQuotaRefusesWhatItCantRun(t *testing.T) {
	none := config.Duration(0)
	tests := []struct {
		name   string
		config quota.QuotaConfig
		want   strict.Errors
	}{
		{"nothing", quota.QuotaConfig{}, strict.Errors{{Path: "$.kinds", Problem: quota.NoKinds},
			{Path: "$", Problem: quota.NoCaps}}},
		{"a kind whose events have no address", quota.QuotaConfig{Kinds: []nostr.Kind{itemKind, 1, 0},
			NewPerDay: atMost(1)}, strict.Errors{{Path: "$.kinds[1]", Problem: quota.BadKind}}},
		{"caps below 0", quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(-1), NewPerDay: atMost(-1),
			EditsPerAddressPerDay: atMost(-1), RenewalsPerAddress: atMost(-1), NewKeysPerNetworkPerDay: atMost(-1)},
			strict.Errors{{Path: "$.activePerCategory", Problem: quota.BadMost},
				{Path: "$.newPerDay", Problem: quota.BadMost},
				{Path: "$.editsPerAddressPerDay", Problem: quota.BadMost},
				{Path: "$.renewalsPerAddress", Problem: quota.BadMost},
				{Path: "$.newKeysPerNetworkPerDay", Problem: quota.BadMost}}},
		{"a new key's cap with no age and no most", quota.QuotaConfig{Kinds: counted, NewKey: &quota.NewKeyQuota{}},
			strict.Errors{{Path: "$.newKey.youngerThan", Problem: quota.NoAge},
				{Path: "$.newKey.newPerDay", Problem: quota.NoMost}}},
		{"a new key's cap with an age of nothing and a most below 0", quota.QuotaConfig{Kinds: counted,
			NewKey: &quota.NewKeyQuota{YoungerThan: &none, NewPerDay: atMost(-1)}},
			strict.Errors{{Path: "$.newKey.youngerThan", Problem: quota.BadAge},
				{Path: "$.newKey.newPerDay", Problem: quota.BadMost}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			q, err := quota.NewQuota(test.config, reader)
			if got, _ := errors.AsType[strict.Errors](err); q != nil || !slices.Equal(got, test.want) {
				t.Errorf("got %v (a quota: %v), want %v", err, q != nil, test.want)
			}
		})
	}

	t.Run("each cap alone runs", func(t *testing.T) {
		for _, c := range []quota.QuotaConfig{
			{Kinds: counted, ActivePerCategory: atMost(0)}, {Kinds: counted, NewPerDay: atMost(0)},
			{Kinds: counted, NewKey: &quota.NewKeyQuota{YoungerThan: days(1), NewPerDay: atMost(0)}},
			{Kinds: counted, EditsPerAddressPerDay: atMost(0)}, {Kinds: counted, RenewalsPerAddress: atMost(0)},
			{Kinds: counted, NewKeysPerNetworkPerDay: atMost(0)}, {Kinds: counted, PublishedAtFixed: true},
		} {
			if _, err := quota.NewQuota(c, reader); err != nil {
				t.Errorf("NewQuota(%+v): %v", c, err)
			}
		}
	})

	t.Run("with no categories, the caps that bind only a version that takes a slot", func(t *testing.T) {
		dates := quota.Reader{Published: publishedOf}
		q, err := quota.NewQuota(quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(1), NewPerDay: atMost(1),
			EditsPerAddressPerDay: atMost(2), RenewalsPerAddress: atMost(1)}, dates)
		want := strict.Errors{{Path: "$.activePerCategory", Problem: quota.NoCategories},
			{Path: "$.editsPerAddressPerDay", Problem: quota.NoCategories},
			{Path: "$.renewalsPerAddress", Problem: quota.NoCategories}}
		if got, _ := errors.AsType[strict.Errors](err); q != nil || !slices.Equal(got, want) {
			t.Errorf("got %v (a quota: %v), want %v", err, q != nil, want)
		}
		for _, c := range []quota.QuotaConfig{
			{Kinds: counted, NewPerDay: atMost(0)},
			{Kinds: counted, NewKey: &quota.NewKeyQuota{YoungerThan: days(1), NewPerDay: atMost(0)}},
			{Kinds: counted, NewKeysPerNetworkPerDay: atMost(0)}, {Kinds: counted, PublishedAtFixed: true},
		} {
			if _, err := quota.NewQuota(c, dates); err != nil {
				t.Errorf("NewQuota(%+v) with no categories: %v", c, err)
			}
		}
	})

	t.Run("no reader of published dates", func(t *testing.T) {
		defer func() {
			if recover() == nil {
				t.Error("NewQuota made a quota with no reader of published dates")
			}
		}()
		_, _ = quota.NewQuota(quota.QuotaConfig{Kinds: counted, NewPerDay: atMost(1)},
			quota.Reader{Category: categoryOf})
	})
}
