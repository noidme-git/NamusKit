package blob

import (
	"crypto/sha256"
	"encoding/hex"
	"hash"
	"io"
	"slices"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// BadDigest is text that isn't a Digest.
const BadDigest strict.Problem = "not a SHA-256: 64 lowercase hexadecimal digits"

// Digest is the SHA-256 of a blob's bytes: the blob's address.
type Digest [sha256.Size]byte

// ParseDigest reads a Digest written as Blossom writes one, in a URL, an auth event's x tag or the X-SHA-256
// header: 64 lowercase hexadecimal digits. It refuses any other text, the same digits in capitals among it, with
// BadDigest.
func ParseDigest(text string) (Digest, error) {
	var digest Digest
	if len(text) != 2*len(digest) {
		return Digest{}, BadDigest
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return Digest{}, BadDigest
		}
	}
	if _, err := hex.Decode(digest[:], []byte(text)); err != nil {
		return Digest{}, BadDigest
	}
	return digest, nil
}

// String writes the digest as ParseDigest reads it: 64 lowercase hexadecimal digits.
func (d Digest) String() string {
	return hex.EncodeToString(d[:])
}

// Hasher is an io.Writer that passes what's written to it on to another writer, and hashes the bytes that writer
// takes. The server writes an upload to its temporary file through one, so the blob's digest and size are ready
// when its last byte is written, without reading the file again.
type Hasher struct {
	to   io.Writer
	sum  hash.Hash
	size int64
}

// NewHasher makes a Hasher that writes to the writer given.
func NewHasher(to io.Writer) *Hasher {
	return &Hasher{to: to, sum: sha256.New()}
}

// Write passes p on, and hashes as much of it as the writer behind took. It returns what that writer returned.
func (h *Hasher) Write(p []byte) (int, error) {
	n, err := h.to.Write(p)
	taken := p[:min(max(n, 0), len(p))]
	h.sum.Write(taken)
	h.size += int64(len(taken))
	return n, err
}

// Digest is the SHA-256 of the bytes written so far.
func (h *Hasher) Digest() Digest {
	var digest Digest
	h.sum.Sum(digest[:0])
	return digest
}

// Size is how many bytes have been written so far.
func (h *Hasher) Size() int64 {
	return h.size
}

// Claims are what an upload's request says its blob's digest is.
type Claims struct {
	// Auth are the x tags of the request's auth event (BUD-11): one of them must name the blob.
	Auth []string
	// Header is the request's X-SHA-256 header, or "" when it gives none: one it gives must name the blob.
	Header string
}

// Check refuses a digest the claims don't name. It refuses with AuthMismatch when none of the auth's x tags is the
// digest, and then with HeaderMismatch when the header is another digest, or not one. A claim names the digest only
// as ParseDigest reads it, in lowercase hexadecimal.
func (c Claims) Check(digest Digest) error {
	written := digest.String()
	if !slices.Contains(c.Auth, written) {
		return AuthMismatch
	}
	if c.Header != "" && c.Header != written {
		return HeaderMismatch
	}
	return nil
}
