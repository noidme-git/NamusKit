// Package blob holds the checks a blob server runs on an upload before it keeps it. Each is a value or a rule with
// no I/O of its own: the server passes in the bytes, the request's host and what the request claims.
//
//   - Rules are what a namespace's blobs must be. Accept reads a blob against them: its type is sniffed from its
//     bytes, never taken from a header or a file name; an image's size is read before any of its pixels are
//     decoded; and an image that carries metadata, such as a location in its Exif, is refused, since the server
//     can't strip it and keep the blob's address. Preflight answers from the size and type an uploader declares,
//     before any byte arrives.
//   - A Hasher is a writer that hashes what it passes on, so the server hashes an upload while writing it to a
//     temporary file. Claims are what the request says the hash is, in its auth event's x tags and its X-SHA-256
//     header, and the Digest must match them.
//   - Namespaces are one server for several apps: the request's host picks a namespace, with its own profile, its
//     own store root and, in its profile, its own quotas.
//
// Every refusal is a Reason: a stable id, which a client maps to its own words, and which the server gives as the rule
// of its X-Reason header (BUD-06), after words of its own. Neither repeats anything from the blob or the request.
//
// Level: atom.
package blob
