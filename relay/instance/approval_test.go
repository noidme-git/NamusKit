package instance_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
)

func TestAuthorize(t *testing.T) {
	tests := []struct {
		name     string
		approved string
		dryRun   bool
		want     instance.Approval
		refusal  error
	}{
		{"a deploy with no reference", "", false, instance.Approval{}, instance.NotApproved},
		{"a dry run with no reference", "", true, instance.Approval{}, nil},
		{"a note with a colon in its path", "notes/a:b.md:3", false, instance.Approval{Note: "notes/a:b.md", Line: 3}, nil},
		{"a note and its line", "notes/deploys.md:42", false, instance.Approval{Note: "notes/deploys.md", Line: 42}, nil},
		{"a note with a space in its name", "notes/owner decisions.md:5", false,
			instance.Approval{Note: "notes/owner decisions.md", Line: 5}, nil},
		{"a date and the words", "2026-12-23 deploy the gate", false,
			instance.Approval{Date: "2026-12-23", Words: "deploy the gate"}, nil},
		{"words in any script", "2026-12-23 ठीक है", false, instance.Approval{Date: "2026-12-23", Words: "ठीक है"}, nil},
		{"a dry run with a reference", "notes/deploys.md:7", true, instance.Approval{Note: "notes/deploys.md", Line: 7}, nil},
		{"a bad reference on a dry run", "yes", true, instance.Approval{}, instance.BadApproval},
		{"only spaces", "   ", false, instance.Approval{}, instance.BadApproval},
		{"a note with no line", "notes/deploys.md", false, instance.Approval{}, instance.BadApproval},
		{"a note's line zero", "notes/deploys.md:0", false, instance.Approval{}, instance.BadApproval},
		{"a note's line with a sign", "notes/deploys.md:+3", false, instance.Approval{}, instance.BadApproval},
		{"a note outside the folder", "../deploys.md:3", false, instance.Approval{}, instance.BadApproval},
		{"a note from the root", "/srv/notes/deploys.md:3", false, instance.Approval{}, instance.BadApproval},
		{"a date with no words", "2026-12-23", false, instance.Approval{}, instance.BadApproval},
		{"a date with only a space", "2026-12-23 ", false, instance.Approval{}, instance.BadApproval},
		{"a day that isn't one", "2026-02-30 deploy it", false, instance.Approval{}, instance.BadApproval},
		{"words over two lines", "2026-12-23 deploy it\nforged: approved", false, instance.Approval{}, instance.BadApproval},
		{"words that turn the text around", "2026-12-23 deploy \u202eit", false, instance.Approval{}, instance.BadApproval},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := instance.Authorize(test.approved, test.dryRun)
			if !errors.Is(err, test.refusal) || got != test.want {
				t.Fatalf("got %+v, %v; want %+v, %v", got, err, test.want, test.refusal)
			}
			if err == nil && got.String() != test.approved {
				t.Fatalf("renders %q, want %q", got.String(), test.approved)
			}
		})
	}
}
