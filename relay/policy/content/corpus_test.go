package content_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// TestACorpusForEachClass: for each class the standard rule maps, texts the screen finds one in and texts it finds
// none in, each sent as a note, and what the rule answers: a found text gets its class's answer, and opens a draft
// only when the class flags; a clean one is accepted, and opens none.
func TestACorpusForEachClass(t *testing.T) {
	corpus := []struct {
		class  string
		found  []string
		want   string // the answer to each found text
		drafts int    // the drafts each found text opens
		clean  []string
	}{
		{class: "contact", want: "reject " + refusedContact, found: []string{
			"call 1234 5678 after six",
			"one two three four five six seven eight",
			"1🙂2🙂3🙂4🙂5🙂6🙂7🙂8",
			"ｃａｌｌ １２３４ ５６７８",
			"mail zorb.flim@example.com today",
			"zorb at example.com",
		}, clean: []string{
			"order 1234567 is ready",
			"room 12, floor 3, gate 45678",
			"two two two two, four four four four",
			"zorb@localhost",
		}},
		{class: "link", want: "reject " + refusedLink, found: []string{
			"see https://example.com/listing today",
			"HTTPS://EXAMPLE.COM",
			"visit shop.example.net now",
			"flimbo.test",
		}, clean: []string{
			"our page example.org and www.example.org",
			"http://example.org/page",
			"e x a m p l e . c o m",
		}},
		{class: "listed", want: "hold " + heldListed, found: []string{
			"selling a zorblat, barely used",
			"ZORBLAT for sale",
			"ｚｏｒｂｌａｔ",
			"z\u200dorblat",
		}, clean: []string{
			"zorblats galore",
			"zorb lat",
		}},
		{class: "watched", want: "accept", drafts: 1, found: []string{
			"a quibbet, boxed",
			"QUIBBET",
		}, clean: []string{
			"quibbets",
			"quib bet",
		}},
		{class: "hushed", want: "shadowReject " + hushed, found: []string{
			"a snorf for you",
			"SNORF",
		}, clean: []string{
			"snorfing",
			"unsnorf",
		}},
	}
	for _, each := range corpus {
		t.Run(each.class, func(t *testing.T) {
			for _, text := range each.found {
				var box inbox
				c := chainOf(t, box.open, rule(standard))
				if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(note(text), noon)))); got != each.want {
					t.Errorf("%q: got %q, want %q", text, got, each.want)
				}
				if len(box.drafts) != each.drafts {
					t.Errorf("%q: got %d drafts, want %d", text, len(box.drafts), each.drafts)
				}
			}
			for _, text := range each.clean {
				var box inbox
				c := chainOf(t, box.open, rule(standard))
				if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(note(text), noon)))); got != "accept" {
					t.Errorf("%q: got %q, want it accepted", text, got)
				}
				if len(box.drafts) != 0 {
					t.Errorf("%q: got %d drafts, want none", text, len(box.drafts))
				}
			}
		})
	}
}
