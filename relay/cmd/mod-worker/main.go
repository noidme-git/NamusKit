// Command mod-worker is a relay operator's moderation worker: it takes the reports people send the operator and the
// drafts the relay's own services write, opens a moderation case for each, answers the reporter, and carries out what
// each case asks next.
//
// Level: organism.
package main

import (
	"fmt"
	"os"
)

func main() {
	fmt.Fprintln(os.Stderr, "mod-worker: not wired yet")
	os.Exit(1)
}
