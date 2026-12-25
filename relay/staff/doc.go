// Package staff is the protocol a relay operator's staff give their moderation worker orders by: the queue of cases
// awaiting a decision, one case in full, the orders that decide a case or act on it, and a read of its evidence. A
// session is a stream each way, such as the standard input and output of a command that SSH runs, so the worker needs
// no listening port. Serve reads one request a line, gives each to a Desk, the worker's seam that carries it out, with
// the member of staff the session is for, and writes one answer a line, in order, until the stream ends. Who the
// member is, the transport says, as the operator's SSH configuration ties a command to each member's key: no request
// names who sends it. That holds only while each key reaches nothing but its command: one that may forward a port or
// a socket reaches the worker's own socket, past the command, and names any member it likes. So each member's line
// in the authorized_keys file of the worker's account restricts the key to the bridge, as mod-worker's doc gives it:
//
//	restrict,command="mod-worker -config /etc/mod-worker/config.json -control -staff 7f3a" ssh-ed25519 AAAAC3Nza…
//
// restrict turns off every forwarding and the terminal (no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty
// on an SSH older than it), and DisableForwarding yes, in a Match block for that account, does so for each of its keys.
//
// Each request is one line of JSON, at most MostRequest bytes before its newline, read strictly (package strict):
//
//	{"v":1,"op":"queue","state":"held","class":"standard","queues":["","market"]}
//	{"v":1,"op":"show","ticket":"R-7K2M-9QXD-4HTA"}
//	{"v":1,"op":"approve","ticket":"R-7K2M-9QXD-4HTA"}
//	{"v":1,"op":"reject","ticket":"R-7K2M-9QXD-4HTA","why":"scam"}
//	{"v":1,"op":"takedown","ticket":"R-7K2M-9QXD-4HTA","why":"scam","banAuthor":true}
//	{"v":1,"op":"ban","ticket":"R-7K2M-9QXD-4HTA","why":"scam","ban":{"type":"key","value":"<64 hex>"}}
//	{"v":1,"op":"vanish","request":{"id":"…","kind":62,"tags":[["relay","ALL_RELAYS"]],…}}
//	{"v":1,"op":"ticket","ticket":"R-7K2M-9QXD-4HTA","to":"reviewing"}
//	{"v":1,"op":"ticket","ticket":"R-7K2M-9QXD-4HTA","queue":"queue.officer"}
//	{"v":1,"op":"evidence","ticket":"R-7K2M-9QXD-4HTA","ref":"…"}
//
// What each op does is the desk's (see Desk), and what each takes:
//
//   - queue: the cases awaiting a decision, any or all of: "state", one of received, acknowledged, held and
//     reviewing; "class", a clock class; and "queues", the staff queues, "" for the general queue.
//   - show: one case, by "ticket", its ticket number as cases.TicketNumber writes it.
//   - approve: the events held for a case, by "ticket", put back.
//   - reject: the events held for a case refused, by "ticket", for "why", a reason id, which it needs.
//   - takedown: what a case is about taken down, by "ticket", for "why", a reason id, which it needs, and "banAuthor",
//     true to ban its author's key too.
//   - ban: one value banned for a case, by "ticket", for "why", a reason id, which it needs: "ban", its type, one of
//     key, network, address, event, hash and device, and its value as the ban list writes it. The worker's own plans
//     write the other types, vanished and held.
//   - vanish: a request to vanish carried out, by "request", the request itself, an event of kind 62.
//   - ticket: one change to a case, by "ticket": "to", the state it moves to, one of acknowledged, reviewing, decided
//     and closed; or "queue", the staff queue it's referred to, "" for the general queue.
//   - evidence: one piece of a case's evidence, by "ticket" and "ref", its reference in the sealed store.
//
// Every order that removes or bans, reject, takedown and ban, gives its reason, so the record a desk keeps of each
// order holds the reason beside the member who gave it. A vanishing's reason is its request, which the person whose
// key it is signed.
//
// A value an op doesn't take is NotForThisOp, one it needs and isn't given is NoValue, and a request that breaks
// another rule is refused with that rule's problem, each at its JSON path.
//
// The answer is {"v":1,"ok":true}, with what the op gives back: "queue", the cases, the soonest due first, at most
// MostQueued of them, and "more":true when there are more; "case", one case in full (CaseView); "ticket", a
// vanishing's case; or "evidence" (Evidence). Or it's {"v":1,"ok":false,"error":"…"}, whose words are the request's
// refusals, as "path: problem", for one that breaks a rule; TooLong for a line longer than a request may be; a problem
// the desk gave (a strict.Problem, or a strict.Errors); or Failed for any other error, so no error's own text, which
// may name a value, leaves the worker. The queue names each case by its ticket number, and gives its subject's type
// alone: only show, which names one case, says what it's about.
//
// A transport that checks what opens a session, such as the line a worker's bridge opens one with to name its member,
// refuses one with Refuse, in the same words, before the session's first request. Serve logs nothing: the worker logs
// and counts what its desk does, never a value.
//
// Level: molecule.
package staff
