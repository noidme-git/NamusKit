// Package control carries a relay's orders to its services over local sockets: the relay's moderation tells a
// search index or a matcher to evict what a takedown names, tells a blob server to delete or quarantine a blob, and
// tells a service that follows the relay to reconcile what it keeps with the relay's store; and a monitor asks any of
// them how it is. Mux routes each op a socket takes to the contract seam that does it, and Client gives the ops to a
// socket as those same seams, so the code that gives orders takes a seam, and its tests take a fake (contracttest).
//
// Each service listens on a Unix socket of its own, in a folder only its owner may use (mode 0700), and the socket is
// its owner's alone (mode 0600), so only the processes of the user the relay's services run as reach it. Listen
// makes the folder when there's none, and refuses one that others may use, or a link in its place; a Client refuses
// a socket, or a folder, that others may use, so no one else can stand in for a service. Both refuse a socket or a
// folder that another user than the program's own owns, as the system lets root past any mode: a socket another user
// made, in a folder that user made, would reach a program run as root. So a command that serves a socket, or gives
// orders on one, runs as the services' user: as root, it refuses their sockets. ListenSocket and DialSocket make and
// reach such a socket, with the same checks, for a service that speaks a protocol of its own over it, as a moderation
// worker's staff channel does.
//
// No package of the relay but this one listens on a Unix socket, as the layout tests check, so every control socket
// keeps these modes.
//
// A connection carries one request and its answer, each one line of JSON, at most MaxLineBytes long before its
// newline:
//
//	{"v":1,"op":"evict","ids":["…"],"addresses":["…"],"keys":["…"],"hashes":["…"]}
//	{"v":1,"op":"delete-blob","hash":"…"}
//	{"v":1,"op":"quarantine","hash":"…"}
//	{"v":1,"op":"reconcile"}
//	{"v":1,"op":"health"}
//
// An eviction gives any of its four lists and leaves out the rest, as contract.Eviction's JSON does. The answer is
// {"v":1,"ok":true}; for health, {"v":1,"ok":true,"health":{"ready":true,"state":"live"}}; or
// {"v":1,"ok":false,"error":"…"}. Its words are UnknownOp for an op the socket doesn't route; the request's
// refusals, as "path: problem", for one that breaks a rule, read strictly (package strict); a problem the service
// gave (a strict.Problem); or Failed for any other error, so no error's own text, which may name a value, leaves the
// service. None of this is logged here: the services and their callers log what they do, as counts.
//
// Level: organism.
package control
