package fold

// work is one call of Fold, Tokens or Key, counted in steps: a step each time one of their loops goes round, and one
// for each byte a library call of theirs reads. A relay's write policy reads each event's text through them while the
// write waits, so their tests hold the count to growth linear in the text: a count, which a busy machine can't move,
// rather than a time.
type work struct {
	// steps is the count so far.
	steps int
}
