package catalogue_test

import (
	"encoding/json"
	"os"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParse reads any document as a catalogue, by the edition the fixture gives and any, and holds Parse to what it
// promises: a refusal within strict's bounds (testkit.CheckRefusal) and no catalogue with it; and a catalogue it takes
// of the edition it asked for at least, with each category its document gives, whose chain runs from the top to the
// category in at most 16 levels with no category twice, each a category whose own chain starts it, and whose chain
// names it as Leaf finds it when it takes listings. Its seeds hold the fixture and every catalogue a unit table
// refuses.
func FuzzParse(f *testing.F) {
	fixture, err := os.ReadFile("testdata/catalogue.json")
	if err != nil {
		f.Fatal(err)
	}
	testkit.CheckSeeds(f, f.Name(), fixture)
	f.Fuzz(func(t *testing.T, document []byte) {
		for _, atLeast := range []int{0, 3} {
			c, err := catalogue.Parse(document, atLeast)
			testkit.CheckRefusal(t, err)
			if err != nil {
				if c != nil {
					t.Errorf("refused a catalogue, giving one")
				}
				continue
			}
			if c.Version() < max(1, atLeast) {
				t.Errorf("took edition %d when asked for %d at least", c.Version(), atLeast)
			}
			var given struct {
				Categories []struct {
					ID string `json:"id"`
				} `json:"categories"`
			}
			if err := json.Unmarshal(document, &given); err != nil || len(given.Categories) == 0 {
				t.Fatalf("took a catalogue whose categories encoding/json reads as %+v (%v)", given, err)
			}
			for _, entry := range given.Categories {
				checkCategory(t, c, entry.ID)
			}
		}
	})
}

// checkCategory checks the category id of a catalogue Parse took: it has it, its chain runs from the top to it in at
// most 16 levels with no category twice, each a category whose own chain starts it, and Leaf finds it by its chain
// when it takes listings.
func checkCategory(t *testing.T, c *catalogue.Catalogue, id string) {
	t.Helper()
	category, found := c.Category(id)
	chain := category.Chain
	if !found || len(chain) == 0 || len(chain) > 16 || chain[len(chain)-1] != id {
		t.Fatalf("took the category %q as %+v (found: %v)", id, category, found)
	}
	for index, ancestor := range chain {
		above, found := c.Category(ancestor)
		if !found || !slices.Equal(above.Chain, chain[:index+1]) || slices.Contains(chain[:index], ancestor) {
			t.Errorf("the chain %q of %q holds %q, whose own chain is %q (found: %v)", chain, id, ancestor,
				above.Chain, found)
		}
	}
	if leaf, found := c.Leaf(chain); category.IsLeaf && (!found || leaf.ID != id) {
		t.Errorf("Leaf found %q (%v) by the chain of %q, which takes listings", leaf.ID, found, id)
	}
}
