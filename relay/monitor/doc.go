// Package monitor checks an instance's modules from outside, as the people who use them reach them, and tells the
// instance's operator when one stops doing what it should, and again when it's back.
//
// A Canary is one check of one module. A Monitor runs its canaries every round, on the clock its Options give, each
// within a time limit, and keeps each canary's state: passing or failing. It tells a Notifier once of each change of
// state, all of one round's changes in one message; a notification that fails is made again after the next round,
// with what has changed by then, so a canary that fails and passes again before anyone heard is told of no more.
//
// A canary's error says why it failed in fixed words, which alerts carry as they are, so an alert never holds a
// module's own text, a URL, a key or what an event holds. Logs hold canaries' names, states, counts and fixed words.
//
// Level: organism.
package monitor
