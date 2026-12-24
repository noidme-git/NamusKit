package policy

// Rule is one step of a chain. It reads an event, with the facts the relay keeps, and gives a verdict, or no
// opinion. A chain calls its rules from one goroutine at a time, so a rule may keep state of its own, such as a rate's
// buckets, without locks.
type Rule interface {
	// ID names the rule in its chain: lowercase letters, digits, "." and "-", as a reason's rule is written. The
	// relay's counts name the rule by it, and so does the reason of a failure of the rule's. No two rules of one chain
	// have one ID.
	ID() string
	// Check gives the rule's verdict on in, which it may read f to give, or false for no opinion. It reads the time
	// from in.Now. It writes no facts: what an accepted or held event teaches the relay, the rule records as a
	// Committer or a HoldCommitter.
	Check(in Input, f Facts) (Verdict, bool)
}

// Committer is a rule that records what an accepted event teaches the relay, such as the counts a quota keeps. Its
// chain calls Commit only once it has accepted the event, after every rule's Check, so a refused event records
// nothing, and a held one only what a HoldCommitter records of it.
type Committer interface {
	// Commit records what in teaches the relay, through w.
	Commit(in Input, w FactsWriter)
}

// HoldCommitter is a rule that records what an event held for review teaches the relay, such as the counts a quota
// keeps, so the events a relay holds count as those it accepts do, and a key can't send more for review than it could
// have taken live. Its chain calls CommitHold only once it holds the event, after every rule's Check, and after the
// relay keeps the event (FactsWriter.Hold).
type HoldCommitter interface {
	// CommitHold records what in, held for review, teaches the relay, through w.
	CommitHold(in Input, w FactsWriter)
}
