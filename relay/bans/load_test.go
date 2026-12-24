package bans_test

import (
	"fmt"
	"net/netip"
	"runtime"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
)

// fileOf is a ban file of count entries, of every subject, with networks of every IPv4 prefix length.
func fileOf(t *testing.T, count int) []byte {
	t.Helper()
	at := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	subjects := []bans.Subject{bans.Key, bans.Event, bans.Hash, bans.Vanished, bans.Device, bans.Held, bans.Network}
	entries := make([]bans.Entry, 0, count)
	for n := range count {
		e := bans.Entry{Subject: subjects[n%len(subjects)], Value: fmt.Sprintf("%064x", n), Why: "spam.repeat",
			Ticket: "T-1", At: at}
		if e.Subject == bans.Network {
			address := netip.AddrFrom4([4]byte{10, byte(n >> 16), byte(n >> 8), byte(n)})
			e.Value = netip.PrefixFrom(address, 8+n%25).Masked().String()
		}
		entries = append(entries, e)
	}
	data, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// parseCost parses data, and gives the list with what the runtime counted while it did: the allocations, and their
// bytes, wherever in Parse they were made.
func parseCost(data []byte) (list *bans.List, allocations, bytes uint64) {
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	list = bans.Parse(data)
	runtime.ReadMemStats(&after)
	return list, after.Mallocs - before.Mallocs, after.TotalAlloc - before.TotalAlloc
}

// TestLoadingALongListCostsNoMoreForEachEntry bounds the work of loading a large list by counts, not by a time, which
// a busy machine can't keep to: for each entry, Parse of 100,000 entries makes at most half as many allocations again,
// taking at most half as many bytes again, as Parse of 10,000 does, so the work grows with the list's length and no
// faster. The runtime counts every allocation, wherever Parse makes it; work that allocates nothing goes uncounted.
func TestLoadingALongListCostsNoMoreForEachEntry(t *testing.T) {
	const short, long = 10_000, 100_000
	shortFile, longFile := fileOf(t, short), fileOf(t, long)
	bans.Parse(shortFile) // what the first Parse sets up once, such as encoding/json's knowledge of a type, isn't counted
	_, shortAllocations, shortBytes := parseCost(shortFile)
	list, longAllocations, longBytes := parseCost(longFile)
	if got := len(list.Entries()); got != long || len(list.Problems()) != 0 {
		t.Fatalf("read %d entries and %d problems, want %d and none", got, len(list.Problems()), long)
	}
	perEntry := func(count uint64, entries int) float64 { return float64(count) / float64(entries) }
	tests := []struct {
		name        string
		short, long float64
	}{
		{"allocations", perEntry(shortAllocations, short), perEntry(longAllocations, long)},
		{"bytes", perEntry(shortBytes, short), perEntry(longBytes, long)},
	}
	for _, test := range tests {
		t.Logf("%s for each entry: %.1f of %d entries, %.1f of %d", test.name, test.short, short, test.long, long)
		if test.long > 1.5*test.short {
			t.Errorf("%s for each entry: %.1f of %d entries, more than half as many again as the %.1f of %d",
				test.name, test.long, long, test.short, short)
		}
	}
}
