package bloblife_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/bloblife"
)

// TestEveryReasonIsItsID pins the id of each reason a decision refuses with, as its whole text. A client maps the id
// to its own words, so an id stays the same once a client knows it: the ids are written out here, never taken from
// the constants. The words before the id and the brackets around it in X-Reason are the server's, which package
// nostr renders, so an error that reaches a log names the id and nothing more.
func TestEveryReasonIsItsID(t *testing.T) {
	tests := []struct {
		reason bloblife.Reason
		id     string
	}{
		{bloblife.Banned, "blob.banned"},
		{bloblife.BannedKey, "blob.key.banned"},
		{bloblife.OwnersFull, "blob.owners"},
		{bloblife.NotOwner, "blob.owner"},
		{bloblife.NoReports, "blob.reports"},
		{bloblife.BadReport, "blob.report"},
		{bloblife.NotHeld, "blob.unknown"},
	}
	for _, tc := range tests {
		if got := tc.reason.Error(); got != tc.id {
			t.Errorf("the reason reads %q, want its id alone: %q", got, tc.id)
		}
	}
}
