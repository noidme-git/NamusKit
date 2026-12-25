// Package monitor checks an instance's modules from outside, as the people who use them reach them, and tells the
// instance's operator when one stops doing what it should, and again when it's back.
//
// A Canary is one check of one module. A Monitor runs its canaries every round, on the clock its Options give, each
// within a time limit, and keeps each canary's state: passing or failing. It tells a Notifier once of each change of
// state, all of one round's changes in one message; a notification that fails is made again after the next round,
// with what has changed by then, so a canary that fails and passes again before anyone heard is told of no more. What
// it last told of each canary outlasts its run in a ToldStore, so a monitor that starts again tells of a canary that
// changed while none ran; ToldJournal keeps it in a file.
//
// ForInstance makes an instance's canaries from its file, one for each module people reach, at the URL its route
// gives; each is also made on its own: NIP11, Accepted and Refused for a relay, Login for a gate in front of one,
// Search for a search relay, Head for a blob server and Hello for a push relay.
//
// A Notifier tells the operator, on a channel the operator picks: Webhook posts the alerts to a service that passes
// them on, as an email or a chat message; GiftWrap sends them to the operator's key as a private message, from a
// mailbox that keeps the monitor's key wherever the operator keeps it. NotifierFor makes the one an instance's file
// names, with the secrets that hold a webhook's URL and credential.
//
// A canary's error says why it failed in fixed words, which alerts carry as they are, so an alert never holds a
// module's own text, a URL, a key or what an event holds. Logs hold canaries' names, states, counts and fixed words.
//
// Level: organism.
package monitor
