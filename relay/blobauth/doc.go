// Package blobauth checks the authorization a Blossom client gives a blob server with a request (BUD-11): a Nostr
// event of kind 24242, signed by the client's key and carried in the request's Authorization header after the scheme
// "Nostr", that names what the request does (its t tag), the blob it does it to (an x tag), perhaps the servers it's
// for (server tags), and when it expires, which is soon. A server that accepts one knows which key asks, and so whose
// a blob is.
//
// It works on values and the time it's given: the caller passes the header and what the request does, and the
// package reads the clock it was made with. It neither logs nor keeps an authorization's contents.
//
// Level: molecule.
package blobauth
