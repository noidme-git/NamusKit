package cases_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
)

func TestTheIDsTheRelaysOwnModulesMakeAreReserved(t *testing.T) {
	hash := strings.Repeat("ab", 32)
	for _, id := range []string{
		cases.DraftIDPrefix + hash,
		cases.RightsIDPrefix + "vanish/" + hash,
		cases.RightsIDPrefix + "export/" + hash,
		"draft:report-1",
		"rights/",
	} {
		if !cases.IsReservedID(id) {
			t.Errorf("IsReservedID(%q) = false; want true: the relay's own modules make such IDs", id)
		}
	}
}

func TestAnIDFromOutsideIsntReserved(t *testing.T) {
	for _, id := range []string{
		"report-1",
		strings.Repeat("ab", 32),
		"draft",
		"drafts:report-1",
		"Draft:report-1",
		"rights",
		"rights:vanish",
		"Rights/vanish",
		"my-rights/vanish",
		" draft:report-1",
		"web:7f3a",
	} {
		if cases.IsReservedID(id) {
			t.Errorf("IsReservedID(%q) = true; want false: it doesn't begin with a prefix a module takes", id)
		}
	}
}
