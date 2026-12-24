package bans

import (
	"fmt"
	"net/netip"
	"testing"
	"time"
)

// TestParseMakesOneMapOperationForEachEntry bounds the work of loading a large list by a count of map operations,
// not by a time, which a busy machine can't keep to: Parse of 100,000 entries, of every subject and with networks of
// every IPv4 prefix length, makes at most one map operation for each entry it reads, however many the list holds.
func TestParseMakesOneMapOperationForEachEntry(t *testing.T) {
	const count = 100_000
	at := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	subjects := []Subject{Key, Event, Hash, Vanished, Device, Held, Network}
	entries := make([]Entry, 0, count)
	for n := range count {
		e := Entry{Subject: subjects[n%len(subjects)], Value: fmt.Sprintf("%064x", n), Why: "spam.repeat",
			Ticket: "T-1", At: at}
		if e.Subject == Network {
			address := netip.AddrFrom4([4]byte{10, byte(n >> 16), byte(n >> 8), byte(n)})
			e.Value = netip.PrefixFrom(address, 8+n%25).Masked().String()
		}
		entries = append(entries, e)
	}
	data, err := Parse(nil).Append(entries...)
	if err != nil {
		t.Fatal(err)
	}
	list := Parse(data)
	if got := len(list.entries); got != count || len(list.problems) != 0 {
		t.Fatalf("read %d entries and %d problems, want %d and none", got, len(list.problems), count)
	}
	if list.mapOperations > count {
		t.Errorf("%d map operations for %d entries, want at most one each", list.mapOperations, count)
	}
}
