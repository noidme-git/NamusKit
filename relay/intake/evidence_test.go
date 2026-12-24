package intake_test

import (
	"context"
	"encoding/base64"
	"fmt"
	"testing"

	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// withMessages is the reporter's report about the bicycle, under report-1, with a message for each of proofs: named
// message-00, message-01 and on, 10 bytes each, with a proof of as many bytes as the proof gives.
func withMessages(proofs ...int) nostr.Event {
	report := reportOn("report-1", "bicycle")
	for index, size := range proofs {
		report.Tags = append(report.Tags, []string{"evidence", "message", fmt.Sprintf("message-%02d", index),
			base64.StdEncoding.EncodeToString(make([]byte, size))})
	}
	return report
}

// proofsOf are the sizes of n proofs that, with the IDs withMessages gives them, make total bytes of evidence.
func proofsOf(n, total int) []int {
	proofs := make([]int, n)
	left := total - 10*n
	for index := range proofs {
		proofs[index] = left / (n - index)
		left -= proofs[index]
	}
	return proofs
}

func TestIntakeBoundsTheEvidence(t *testing.T) {
	ctx := context.Background()
	elevenPieces := withMessages(proofsOf(9, 900)...)
	elevenPieces.Tags = append(elevenPieces.Tags, []string{"evidence", "media", photo},
		[]string{"evidence", "link", "https://example.com/listing/7"})
	tests := []struct {
		name   string
		limits intake.EvidenceLimits
		report nostr.Event
		// want is the problem the report is refused with; empty when it opens its case.
		want strict.Problem
	}{
		{"10 messages and 64 KiB of evidence", intake.EvidenceLimits{}, withMessages(proofsOf(10, 64<<10)...), ""},
		{"an 11th message", intake.EvidenceLimits{}, withMessages(proofsOf(11, 1_100)...), intake.TooMuchEvidence},
		{"a byte past 64 KiB", intake.EvidenceLimits{}, withMessages(proofsOf(10, 64<<10+1)...),
			intake.TooMuchEvidence},
		{"an 11th piece, of any kind", intake.EvidenceLimits{}, elevenPieces, intake.TooMuchEvidence},
		{"the operator's own limits", intake.EvidenceLimits{Pieces: 2, Bytes: 100}, withMessages(proofsOf(2, 100)...),
			""},
		{"a piece past the operator's own", intake.EvidenceLimits{Pieces: 2, Bytes: 100},
			withMessages(proofsOf(3, 100)...), intake.TooMuchEvidence},
		{"a byte past the operator's own", intake.EvidenceLimits{Pieces: 2, Bytes: 100},
			withMessages(proofsOf(2, 101)...), intake.TooMuchEvidence},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, func(o *intake.Options) { o.Evidence = test.limits })
			result, err := f.intake.Wrap(ctx, wrapped(t, test.report), intake.Origin{})
			if err != nil {
				t.Fatal(err)
			}
			if test.want == "" {
				if result.Outcome != intake.Opened {
					t.Errorf("outcome %q (%q); want opened", result.Outcome, result.Problem)
				}
				return
			}
			if result.Outcome != intake.Refused || result.Problem != test.want {
				t.Errorf("outcome %q (%q); want refused by intake (%q)", result.Outcome, result.Problem, test.want)
			}
			if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
				t.Errorf("cases %v, material %v; want none", f.cases.opened, f.material.order)
			}
			if result.Update.State != intake.TicketFailed {
				t.Errorf("update %+v; want the ticket failed, so the person may file again", result.Update)
			}
		})
	}
}
