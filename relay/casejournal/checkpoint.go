package casejournal

import (
	"bytes"
	"crypto/ed25519"
	"crypto/x509"
	"encoding/hex"
	"encoding/pem"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ErrAuditKey is an audit key that isn't an Ed25519 private key as PKCS #8 in PEM: one "PRIVATE KEY" block alone in
// its file, as `openssl genpkey -algorithm ed25519` writes it; no audit key at all; or a retired key that isn't an
// Ed25519 public key. Its text never holds the key's bytes.
const ErrAuditKey Error = "casejournal: an audit key that isn't an Ed25519 private key, as PKCS #8 in PEM"

// ErrSignature is a checkpoint whose signature isn't one, over its line, of the audit key or a retired key.
const ErrSignature Error = "casejournal: a checkpoint the audit key didn't sign"

// How checkpoints are made.
const (
	// opCheckpoint is a checkpoint's op.
	opCheckpoint = "checkpoint"
	// journalActor is the actor of the lines the store writes of its own accord.
	journalActor Actor = "system:journal"
	// signingContext comes before a checkpoint's canonical form in what the audit key signs, so a signature over a
	// checkpoint means nothing else.
	signingContext = "casejournal checkpoint v1\n"
	// checkpointEvery is how many lines a checkpoint follows after the one before.
	checkpointEvery = 1000
	// checkpointInterval is how long after a checkpoint, or the journal's first line, the first line written makes
	// another.
	checkpointInterval = time.Hour
)

// checkpointData is a checkpoint's data: the public half of the key that signs it, and the signature, each as
// lowercase hex.
type checkpointData struct {
	Key string `json:"key"`
	Sig string `json:"sig,omitempty"`
}

// signer signs checkpoints with the audit key. The key sits in a function, so no printing of a store reaches it.
type signer struct {
	public string // the key's public half, as 64 lowercase hex digits
	sign   func(message []byte) []byte
}

// signerOf reads the audit key from its key file: an Ed25519 private key, as PKCS #8 in PEM. It returns ErrAuditKey
// for anything else, and clears what it read of the file.
func signerOf(k keyfile.Key) (signer, error) {
	data := k.Bytes()
	defer clear(data)
	block, rest := pem.Decode(data)
	if block == nil || block.Type != "PRIVATE KEY" || len(block.Headers) > 0 || len(bytes.TrimSpace(rest)) > 0 {
		return signer{}, ErrAuditKey
	}
	defer clear(block.Bytes)
	parsed, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	private, isEd25519 := parsed.(ed25519.PrivateKey)
	if err != nil || !isEd25519 {
		return signer{}, ErrAuditKey
	}
	return signer{
		public: hex.EncodeToString(private.Public().(ed25519.PublicKey)),
		sign:   func(message []byte) []byte { return ed25519.Sign(private, message) },
	}, nil
}

// signed is l, a checkpoint numbered and linked, with its data: the audit key's public half, and its signature over
// the signing context and l's canonical form with that data alone.
func (s signer) signed(l line) (line, error) {
	var err error
	if l.Data, err = encode(checkpointData{Key: s.public}); err != nil {
		return line{}, err
	}
	message, err := l.canonical()
	if err != nil {
		return line{}, err
	}
	sig := s.sign(append([]byte(signingContext), message...))
	l.Data, err = encode(checkpointData{Key: s.public, Sig: hex.EncodeToString(sig)})
	return l, err
}

// keyring is the public keys a checkpoint may be signed with: the audit key's, and those of the keys it replaced.
//
// Bound: fixed, Options.AuditKey's and Options.Retired's, as Open reads them.
type keyring struct {
	audit string                       // the audit key's public half, as hex
	keys  map[string]ed25519.PublicKey // every key's public half, by its hex
}

// keyringOf is the keys checkpoints are checked against: the audit key's public half, and the retired keys'. It
// returns ErrAuditKey for a retired key that isn't an Ed25519 public key.
func keyringOf(audit signer, retired []ed25519.PublicKey) (keyring, error) {
	public, err := hex.DecodeString(audit.public)
	if err != nil {
		return keyring{}, ErrAuditKey
	}
	ring := keyring{audit: audit.public, keys: map[string]ed25519.PublicKey{audit.public: public}}
	for _, key := range retired {
		if len(key) != ed25519.PublicKeySize {
			return keyring{}, ErrAuditKey
		}
		ring.keys[hex.EncodeToString(key)] = key
	}
	return ring, nil
}

// signedBy is the key that signed l, as hex, when l is a checkpoint signed by one of the ring's keys: about no case,
// its data a key the ring has and a signature by it over the signing context and l's canonical form without the
// signature; false when it isn't.
func (k keyring) signedBy(l line) (string, bool) {
	var data checkpointData
	if l.Case != "" || strict.Decode(l.Data, &data) != nil || !isLowercaseHex(data.Sig, 2*ed25519.SignatureSize) {
		return "", false
	}
	public, found := k.keys[data.Key]
	if !found {
		return "", false
	}
	sig, err := hex.DecodeString(data.Sig)
	if err != nil {
		return "", false
	}
	unsigned := l
	if unsigned.Data, err = encode(checkpointData{Key: data.Key}); err != nil {
		return "", false
	}
	message, err := unsigned.canonical()
	if err != nil || !ed25519.Verify(public, append([]byte(signingContext), message...), sig) {
		return "", false
	}
	return data.Key, true
}
