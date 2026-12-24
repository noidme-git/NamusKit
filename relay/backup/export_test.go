package backup

import (
	"bytes"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// The package's internal seams, for its own tests alone.

// Seal seals plain as a backup named name, to the backup key whose public half key holds, as Make seals the archive
// it builds.
func Seal(key keyfile.Key, name string, plain []byte) ([]byte, error) {
	to, err := publicKey(key)
	if err != nil {
		return nil, err
	}
	var sealed bytes.Buffer
	s, err := newSealer(to, name, &sealed)
	if err != nil {
		return nil, err
	}
	if _, err := s.Write(plain); err != nil {
		return nil, err
	}
	if err := s.Close(); err != nil {
		return nil, err
	}
	return sealed.Bytes(), nil
}

// ChunkSize is how many bytes of the archive each sealed part holds, but the last.
const ChunkSize = chunkSize

// Authorization is the SigV4 Authorization header the S3 target signs a request with: its method, its path as it
// stands before escaping, its headers by their lower-case names, and the hex SHA-256 of its payload, for a key ID and
// secret, in a region, at a time.
func Authorization(method, path string, headers [][2]string, payload, keyID, secret, region string,
	at time.Time) string {
	return authorization(signedRequest{method: method, path: escapePath(path), headers: headers, payload: payload},
		s3Access{region: region, keyID: keyID, secret: func() []byte { return []byte(secret) }}, at)
}
