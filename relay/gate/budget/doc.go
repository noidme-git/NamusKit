// Package budget is what a relay's gate lets one network, connection, login or device spend: how much a read may ask
// and how often, how many connections and subscriptions it may hold at once, and how often it may write the events a
// relay paces by who sends them. Limits gives the numbers, each off while it's zero, and a Budget keeps what each has
// spent, in package ratelimit's buckets on an injected clock, under keyed hashes: it holds no address, public key or
// device in clear. The same Limits give what a relay publishes of them in its information document (Limitation, as
// package nip11 writes it), so it publishes no number it doesn't enforce.
//
// An operator's profile gives Limits as a JSON section, in the form Limits documents, which package strict reads; and
// Check refuses what a budget can't keep, each fault at its path, for a profile and for New alike.
//
// A connection's asks go through the Connection that Open gives it, which says, as a Decision, whether each may go
// on, and if not, the Refusal and how long until the budget can pay. A refused ask spends nothing. Words give a
// decision the code and words a relay sends it with, as package nostr's Reason writes them: an operator's profile
// words the refusals, by their ids, and the package's own words are neutral defaults.
//
// It works on values and the time it's given: no I/O and no logging.
//
// Level: molecule.
package budget
