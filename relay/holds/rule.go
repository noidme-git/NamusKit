package holds

import (
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems this package finds in a page's rules, beside strict's own and those it shares with package cases: a
// reason or a class that isn't one is cases.BadIdentifier, and a duration of no time cases.NoTime. Each says what the
// value must be, never what it was.
const (
	// NoValue is a value a rule must give that it leaves out or gives as null, its name and its number of
	// reporters, or a list given with nothing in it, which a rule leaves out when it has none.
	NoValue strict.Problem = "no value"
	// BadName is a rule's name that isn't 1 to 64 bytes of lowercase letters, digits, "." and "-".
	BadName strict.Problem = "not a rule's name: 1 to 64 bytes of lowercase letters, digits, . and -"
	// TakenName is a rule's name a rule before it has: the journal names a hold's rule by it.
	TakenName strict.Problem = "a rule's name a rule before it has"
	// BadArea is an area that isn't a geohash: 1 to 12 of 0-9 and b-z, without i, l and o.
	BadArea strict.Problem = "not an area: a geohash of 1 to 12 of 0-9 and b-z, without i, l and o"
	// BadCount is a number of reporters below zero, or a limit of reports below one, which a rule leaves out for
	// none.
	BadCount strict.Problem = "not a count: reporters from 0, and a limit of reports from 1"
	// NoWindow is a rule that counts more than one report, or a reporter's reports against a limit, with no window
	// to count them in.
	NoWindow strict.Problem = "a rule that counts reports with no window: give the window"
	// NoOneCounted is a window, a reporter's age or a limit of reports on a rule that holds on the report alone, so
	// counts no one.
	NoOneCounted strict.Problem = "a window, age or limit on a rule of no reporters, which counts no one"
	// HoldsEveryReport is a rule of no reporters that names no reason or class, so any one person could hold
	// anything with one report of any kind.
	HoldsEveryReport strict.Problem = "a rule of no reporters that names no reason or class: name what it holds on"
	// BadQueue is a queue's name that isn't 1 to 128 ASCII letters, digits, and - _ . or :, so it names a queue the
	// operator's console knows, never an address.
	BadQueue strict.Problem = "not a queue: 1 to 128 ASCII letters, digits, and - _ . or :"
)

// Rules are the rules a page sets, in the order Decide tries them. Their JSON is a list of rules, each an object
// whose keys are name and reporters, which every rule gives, and reasons, classes, areas, window, minReporterAge,
// reporterLimit, quarantine and queue, which it leaves out when it has none; durations as config.Duration reads
// them, such as "24h" and "7d".
type Rules []Rule

// UnmarshalJSON reads a page's rules strictly, all or none, each refusal at its path, as in $[1].window. It refuses a
// rule with no name or number of reporters; a name that isn't one, or that a rule before it has; a reason or a class
// that isn't 1 to 128 bytes of UTF-8; an area that isn't a geohash; a number of reporters below zero, a limit of
// reports below one and a duration of no time; a rule that counts more than one report, or a reporter's rate, with no
// window; a rule of no reporters that names no reason or class, which would hold every report on its own; a window,
// an age or a limit on a rule of no reporters; and a queue that isn't a name.
func (r *Rules) UnmarshalJSON(raw []byte) error {
	var wire []wireRule
	if err := strict.Decode(raw, &wire); err != nil {
		return err
	}
	var refusals strict.Collector
	names := map[string]bool{}
	for index, rule := range wire {
		if refusals.IsFull() {
			break
		}
		path := "$[" + strconv.Itoa(index) + "]"
		rule.check(&refusals, path)
		if rule.Name != nil && names[*rule.Name] {
			refusals.Refuse(path+".name", TakenName)
		}
		if rule.Name != nil {
			names[*rule.Name] = true
		}
	}
	if err := refusals.Err(); err != nil {
		return err
	}
	rules := make(Rules, len(wire))
	for index, rule := range wire {
		rules[index] = rule.value()
	}
	*r = rules
	return nil
}

// wireRule is a rule as a page gives it: a key left out, or given as null, stays nil.
type wireRule struct {
	Name           *string          `json:"name"`
	Reasons        *[]string        `json:"reasons"`
	Classes        *[]string        `json:"classes"`
	Areas          *[]string        `json:"areas"`
	Reporters      *int             `json:"reporters"`
	Window         *config.Duration `json:"window"`
	MinReporterAge *config.Duration `json:"minReporterAge"`
	ReporterLimit  *int             `json:"reporterLimit"`
	Quarantine     *bool            `json:"quarantine"`
	Queue          *string          `json:"queue"`
}

// check refuses what the rule breaks, at each value's path under path, in the order of a rule's keys.
func (w wireRule) check(refusals *strict.Collector, path string) {
	switch {
	case w.Name == nil:
		refusals.Refuse(path+".name", NoValue)
	case !isRuleName(*w.Name):
		refusals.Refuse(path+".name", BadName)
	}
	checkList(refusals, path+".reasons", w.Reasons, isIdentifier, cases.BadIdentifier)
	checkList(refusals, path+".classes", w.Classes, isIdentifier, cases.BadIdentifier)
	checkList(refusals, path+".areas", w.Areas, isGeohash, BadArea)
	countsNoOne := w.Reporters != nil && *w.Reporters == 0
	switch {
	case w.Reporters == nil:
		refusals.Refuse(path+".reporters", NoValue)
	case *w.Reporters < 0:
		refusals.Refuse(path+".reporters", BadCount)
	case countsNoOne && w.Reasons == nil && w.Classes == nil:
		refusals.Refuse(path+".reporters", HoldsEveryReport)
	}
	for _, given := range []struct {
		key      string
		duration *config.Duration
	}{{"window", w.Window}, {"minReporterAge", w.MinReporterAge}} {
		switch {
		case given.duration == nil:
		case time.Duration(*given.duration) <= 0:
			refusals.Refuse(path+"."+given.key, cases.NoTime)
		case countsNoOne:
			refusals.Refuse(path+"."+given.key, NoOneCounted)
		}
	}
	switch {
	case w.ReporterLimit == nil:
	case *w.ReporterLimit < 1:
		refusals.Refuse(path+".reporterLimit", BadCount)
	case countsNoOne:
		refusals.Refuse(path+".reporterLimit", NoOneCounted)
	}
	countsReports := w.Reporters != nil && *w.Reporters > 1 || w.ReporterLimit != nil && *w.ReporterLimit >= 1
	if w.Window == nil && countsReports && !countsNoOne {
		refusals.Refuse(path+".window", NoWindow)
	}
	if w.Queue != nil && !isPlainName(*w.Queue) {
		refusals.Refuse(path+".queue", BadQueue)
	}
}

// value is the rule a checked wireRule holds.
func (w wireRule) value() Rule {
	rule := Rule{Name: *w.Name, Reporters: *w.Reporters}
	if w.Reasons != nil {
		rule.Reasons = *w.Reasons
	}
	if w.Classes != nil {
		rule.Classes = *w.Classes
	}
	if w.Areas != nil {
		rule.Areas = *w.Areas
	}
	if w.Window != nil {
		rule.Window = time.Duration(*w.Window)
	}
	if w.MinReporterAge != nil {
		rule.MinReporterAge = time.Duration(*w.MinReporterAge)
	}
	if w.ReporterLimit != nil {
		rule.ReporterLimit = *w.ReporterLimit
	}
	if w.Quarantine != nil {
		rule.Quarantine = *w.Quarantine
	}
	if w.Queue != nil {
		rule.Queue = *w.Queue
	}
	return rule
}

// checkList refuses a list given with nothing in it, and each of its values isValid refuses, with problem.
func checkList(refusals *strict.Collector, path string, values *[]string, isValid func(string) bool,
	problem strict.Problem) {
	if values == nil {
		return
	}
	if len(*values) == 0 {
		refusals.Refuse(path, NoValue)
	}
	for index, value := range *values {
		if refusals.IsFull() {
			return
		}
		if !isValid(value) {
			refusals.Refuse(path+"["+strconv.Itoa(index)+"]", problem)
		}
	}
}

// isRuleName reports whether text is 1 to 64 bytes of lowercase letters, digits, "." and "-".
func isRuleName(text string) bool {
	if len(text) == 0 || len(text) > 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '.' && c != '-' {
			return false
		}
	}
	return true
}

// isIdentifier reports whether text is 1 to 128 bytes of UTF-8, as a case's reason and class are.
func isIdentifier(text string) bool {
	return len(text) > 0 && len(text) <= 128 && utf8.ValidString(text)
}

// geohashAlphabet is a geohash's 32 symbols: the digits and the lowercase letters but a, i, l and o.
const geohashAlphabet = "0123456789bcdefghjkmnpqrstuvwxyz"

// isGeohash reports whether text is a geohash of 1 to 12 symbols.
func isGeohash(text string) bool {
	if len(text) == 0 || len(text) > 12 {
		return false
	}
	for _, c := range []byte(text) {
		if strings.IndexByte(geohashAlphabet, c) < 0 {
			return false
		}
	}
	return true
}

// isPlainName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :, as a queue's name is: no
// space or @, so it can't carry an address by mistake.
func isPlainName(text string) bool {
	if len(text) == 0 || len(text) > 128 {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}
