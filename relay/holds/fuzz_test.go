package holds_test

import (
	"regexp"
	"testing"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// ruleShapes are the shapes Rules promises, each written from the words of its problem's doc, apart from the code
// that checks it.
type ruleShapes struct {
	name, area, queue *regexp.Regexp
}

// newRuleShapes compiles the shapes: a rule's name, an area and a queue's name.
func newRuleShapes() ruleShapes {
	return ruleShapes{
		name:  regexp.MustCompile(`^[a-z0-9.-]{1,64}$`),
		area:  regexp.MustCompile(`^[0-9b-hjkmnp-z]{1,12}$`),
		queue: regexp.MustCompile(`^[A-Za-z0-9_.:-]{1,128}$`),
	}
}

// FuzzRules reads any document as a page's rules and holds Rules to what it promises: a refusal within strict's
// bounds (testkit.CheckRefusal), with nothing kept; and rules it takes, each of which keeps to its doc: a name of its
// own, reasons and classes of 1 to 128 bytes of UTF-8, geohash areas, a list only with something in it, counts and
// durations from zero, a window for a rule that counts reports, a reason or a class, and no window, age or limit, for
// a rule of no reporters, and a queue's name. Its seeds hold a page's two rules and every page a unit table refuses.
func FuzzRules(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(pageRules))
	shapes := newRuleShapes()
	f.Fuzz(func(t *testing.T, raw []byte) {
		var rules holds.Rules
		err := rules.UnmarshalJSON(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if rules != nil {
				t.Errorf("refused a page, keeping %+v", rules)
			}
			return
		}
		named := map[string]bool{}
		for _, rule := range rules {
			if named[rule.Name] {
				t.Errorf("took two rules named %q", rule.Name)
			}
			named[rule.Name] = true
			shapes.check(t, rule)
		}
	})
}

// check checks a rule Rules took against its doc.
func (shapes ruleShapes) check(t *testing.T, rule holds.Rule) {
	t.Helper()
	if !shapes.name.MatchString(rule.Name) {
		t.Errorf("took a rule named %q", rule.Name)
	}
	for _, list := range []struct {
		values  []string
		isValid func(string) bool
	}{
		{rule.Reasons, isIdentifier}, {rule.Classes, isIdentifier}, {rule.Areas, shapes.area.MatchString},
	} {
		if list.values != nil && len(list.values) == 0 {
			t.Errorf("took a rule with a list of nothing: %+v", rule)
		}
		for _, value := range list.values {
			if !list.isValid(value) {
				t.Errorf("took %q in the rule %+v", value, rule)
			}
		}
	}
	if rule.Reporters < 0 || rule.ReporterLimit < 0 || rule.Window < 0 || rule.MinReporterAge < 0 {
		t.Errorf("took a count or a duration below zero: %+v", rule)
	}
	if (rule.Reporters > 1 || rule.ReporterLimit > 0) && rule.Window == 0 {
		t.Errorf("took a rule that counts reports with no window: %+v", rule)
	}
	if rule.Reporters == 0 && (rule.Reasons == nil && rule.Classes == nil || rule.Window != 0 ||
		rule.MinReporterAge != 0 || rule.ReporterLimit != 0) {
		t.Errorf("took a rule of no reporters that holds every report, or counts someone: %+v", rule)
	}
	if rule.Queue != "" && !shapes.queue.MatchString(rule.Queue) {
		t.Errorf("took the queue %q", rule.Queue)
	}
}

// isIdentifier reports whether text is 1 to 128 bytes of UTF-8, as a reason and a class are.
func isIdentifier(text string) bool {
	return len(text) >= 1 && len(text) <= 128 && utf8.ValidString(text)
}
