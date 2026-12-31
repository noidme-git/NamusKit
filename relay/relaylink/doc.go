// Package relaylink is the relay a program reads events from, as the program's configuration names it: its WebSocket
// URL, its message limit, and how the events it stores are read.
//
//	"relay": {"url": "ws://[::1]:7777/", "maxMessage": 131072, "scan": ["/usr/local/bin/relay", "scan"]}
//
// A program follows the events that arrive over the relay's socket, and reads those the relay stores through its
// scan: a command that prints them newest first, one event's JSON on each line, as package follow's ScanSource runs
// it. A scan gives a second's events whole, however many an author dates into it, where a read over the socket gives
// them only as far as the relay's cap on a read, so an event past the cap would go unread. A configuration names the
// scan, or says the relay has none ("socketOnly"), and Check refuses one that says neither, so a scan forgotten is
// never read over the socket in its place.
//
// Open makes the Link a program reads the relay through, and each follower a Link makes reads the stored events from
// the scan. DialOptions are how a program's own connections to the relay dial it, such as those it publishes on.
//
// Level: organism.
package relaylink
