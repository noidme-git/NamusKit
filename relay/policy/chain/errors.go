package chain

import (
	"strconv"
	"strings"
)

// Fault is what New refuses a chain for.
type Fault string

// The faults New finds.
const (
	// BadRuleID is a rule whose ID isn't a rule's name as a reason writes one: lowercase letters, digits, "." and
	// "-".
	BadRuleID Fault = `a rule ID that isn't lowercase letters, digits, "." and "-"`
	// RepeatedRuleID is a rule whose ID a rule before it has.
	RepeatedRuleID Fault = "a rule ID an earlier rule has"
	// BadFailedWords are failure words that aren't one line a client reads as a reason's words.
	BadFailedWords Fault = "failure words that aren't one line a client reads"
	// BadHeldWords are held words that aren't one line a client reads as a reason's words.
	BadHeldWords Fault = "held words that aren't one line a client reads"
)

// Error renders the fault.
func (f Fault) Error() string {
	return string(f)
}

// Error is one of New's refusals: a fault of the rule at index Rule in the rules New was given, or of its options
// when Rule is -1.
type Error struct {
	// Rule is the index of the rule at fault, or -1 for the options.
	Rule int
	// Fault is what's wrong.
	Fault Fault
}

// Error renders the refusal as "rule 2: …", or "options: …".
func (e Error) Error() string {
	if e.Rule < 0 {
		return "options: " + string(e.Fault)
	}
	return "rule " + strconv.Itoa(e.Rule) + ": " + string(e.Fault)
}

// Errors is every refusal New gives: the rules' faults in the rules' order, then the options'.
type Errors []Error

// Error renders the refusals on one line, separated by semicolons.
func (e Errors) Error() string {
	parts := make([]string, len(e))
	for index, refusal := range e {
		parts[index] = refusal.Error()
	}
	return strings.Join(parts, "; ")
}
