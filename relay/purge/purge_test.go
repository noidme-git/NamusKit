package purge_test

import (
	"context"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/purge"
)

// TestNoCachePurgesNothingAndSucceeds: the purger of a server no cache stands in front of is a CachePurger whose every
// purge succeeds at once, whatever it's asked to drop and whenever, so the server that holds it never tries again.
func TestNoCachePurgesNothingAndSucceeds(t *testing.T) {
	ended, end := context.WithCancel(context.Background())
	end()
	tests := []struct {
		name string
		ctx  context.Context
		urls []string
	}{
		{"no URLs", context.Background(), nil},
		{"a blob's URLs", context.Background(), []string{"https://blobs.example/" + hash, "https://blobs.example/" +
			hash + ".jpg"}},
		{"after its context has ended", ended, []string{"https://blobs.example/" + hash}},
	}
	var purger contract.CachePurger = purge.NoCache{}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if err := purger.Purge(tc.ctx, tc.urls); err != nil {
				t.Fatalf("Purge: %v; want nil", err)
			}
		})
	}
}

// hash is a blob's hash, made up for the test.
var hash = strings.Repeat("ab", 32)
