// Package blobstore keeps a blob server's blobs' bytes in a Store, under their hashes, written whole or not at all.
// Disk is the store on a mounted volume: sharded folders, each upload a file that's synced and then renamed into
// place.
//
// A hash is the only name a store takes: the SHA-256 of a blob's bytes, as 64 lowercase hex digits, checked before
// any file is touched, so no request leads it to a path of the request's choosing.
//
// Level: organism.
package blobstore
