// Package gate holds the rules a relay's gate applies to each connection, before what it asks reaches the relay
// behind it: who may read which kinds of events (ReadPolicy). Each rule is a pure function from what a connection
// asks and what the gate knows of it (Session) to a Refusal, or none.
//
// An operator's profile gives the rules; a kind no rule decides is refused, so a profile that serves every other kind
// ends with a rule that names no kinds.
//
// It works on values only: no I/O, no clock and no logging. The time comes in as a value.
//
// Level: atom.
package gate
