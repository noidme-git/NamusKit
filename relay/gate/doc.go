// Package gate holds the rules a relay's gate applies to each connection, before what it asks reaches the relay
// behind it: who may read which kinds of events (ReadPolicy); who may write them, and with what attestation
// (WritePolicy and AttestPolicy); which bans close a connection or refuse a login (Bans, over package bans); and which
// events the relay sends a connection are dropped on their way (ServeFilter). Each rule is a pure function from what a
// connection asks and what the gate knows of it (Session) to a Refusal, or none, and Words gives a refusal the code
// and words a relay sends it with, as package nostr's Reason writes them.
//
// An operator's profile, a JSON file that ParseProfile reads strictly (Profile), gives the rules, the list files of
// the keys they name (moderators, operators) and the ban file, the apps whose attestations the relay takes, the
// budgets each network, connection, login and device spends (package budget's Limits), and the words of the rules'
// refusals and of the budget's, which Profile's Reason and BudgetReason send them in; an app's values are parameters,
// and the package's own words, and package budget's, are neutral defaults. A kind no rule decides is refused, so a
// profile that serves or takes every other kind ends with a rule that names no kinds; and a value a rule doesn't name
// refuses, as the strictest one does.
//
// Attestation has two halves. A provider, App Attest or another, verifies a proof's signatures and certificates and
// gives what it attests (Attestation); AttestPolicy checks the rest, the app, the challenge and a replay, and each
// write rule's mode decides what a write without one meets.
//
// It works on values only: no I/O, no clock and no logging. The time comes in as a value. Its profile composes the
// rules with package budget's limits, so one file gives both, and the package sits at budget's level.
//
// Level: molecule.
package gate
