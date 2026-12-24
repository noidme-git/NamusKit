package policytest_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

func TestFactsKeepTallies(t *testing.T) {
	var f policy.FactsWriter = &policytest.Facts{}
	if got := f.Tally("quota:new:alice"); got != (policy.Tally{}) {
		t.Errorf("a tally never set is %+v, want the zero Tally", got)
	}
	first, second := policy.Tally{N: 1, Lapses: now.Add(time.Hour)}, policy.Tally{N: 2, Lapses: now.Add(time.Hour)}
	f.SetTally("quota:new:alice", first)
	f.SetTally("quota:new:bob", second)
	if got := f.Tally("quota:new:alice"); got != first {
		t.Errorf("alice's tally is %+v, want %+v", got, first)
	}
	f.SetTally("quota:new:alice", second)
	if got := f.Tally("quota:new:alice"); got != second {
		t.Errorf("alice's tally set again is %+v, want %+v in place of what was kept", got, second)
	}
}
