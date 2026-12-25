// Package policy is a relay's write policy at its smallest: the values and seams every rule and every chain of rules
// share. An Input is one event as the relay received it, and where from. A Rule reads it, with the Facts the relay
// keeps about what came before, and gives a Verdict, or no opinion: accept, reject, refuse in silence
// (ShadowReject), or hold for review. A Rule that is also a Committer records what it learnt, through a FactsWriter,
// once its chain accepts the event; one that is a HoldCommitter, once its chain holds it.
//
// Package chain runs a profile's rules in order and decides; package profile reads a profile and builds its chain;
// each rule package registers its rules with a profile's Registry; and package plugin reads the requests a relay
// makes of its write-policy plugin and writes the replies. Every write rule of one relay runs in that one chain, in
// one process, as the relay runs one write-policy plugin. Package policytest is their test support.
//
// It holds values and interfaces only: no I/O, no clock and no logging. The time comes in as a value.
//
// Level: atom.
package policy
