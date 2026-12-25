package main

import (
	"fmt"
	"io"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// problem is a refusal of the worker's own: of its configuration, its profile or its keys. It names the rule, never a
// value.
type problem string

// Error renders the refusal.
func (p problem) Error() string { return string(p) }

const (
	// errNoSecret is a key the profile names no secret for.
	errNoSecret problem = "a key with no secret: name the file that holds it with #secret:name"
	// errSameKey is a report key that is the operator's.
	errSameKey problem = "the report key is the operator's: give each role a key of its own"
)

// keyNames are the secrets the worker's keys are read from, as its profile writes them: each "#secret:" and a name the
// instance's secrets map to the path of the file that holds the key, never the key itself (package config).
type keyNames struct {
	// Operator names the operator's key, which signs the notices and labels the worker sends, and seals each export
	// to the key it's about: 64 hex digits or an nsec.
	Operator config.Secret `json:"operator"`
	// Report names the key people send their reports to, which opens their gift wraps, and the operator's catalogue
	// announces: 64 hex digits or an nsec, and never the operator's key, so a mailbox that leaks gives up one role, not
	// both (AR2).
	Report config.Secret `json:"report"`
	// Audit names the key the case journal signs its checkpoints with: an Ed25519 private key, as PKCS #8 in PEM.
	Audit config.Secret `json:"audit"`
	// Master names the sealed store's master key, which wraps the data keys of case material: 64 hex digits.
	Master config.Secret `json:"master"`
	// Evidence names the public half of the evidence key the operator keeps off the server, which the sealed store
	// seals records to: 64 hex digits.
	Evidence config.Secret `json:"evidence"`
}

// workerKeys are the worker's keys, read: the two roles' signing keys, each in a holder that never gives it out, and
// the keys the case journal and the sealed store check as they open.
type workerKeys struct {
	operator, report        *seal.LocalHolder
	audit, master, evidence keyfile.Key
}

// loadKeys reads the keys names give from the files the instance's secrets, in scope, map them to, each through
// package keyfile, which refuses a file its owner alone may not read; and makes the holders of the two signing keys,
// with random for their signatures. It refuses a key named by no secret (errNoSecret), one whose secret the instance
// doesn't map (config.UnknownSecret), keyfile's refusals of a file, which name its path, never what it holds, and a
// report key that is the operator's (errSameKey).
func loadKeys(scope config.Scope, names keyNames, random io.Reader) (workerKeys, error) {
	read := func(role string, secret config.Secret) (keyfile.Key, error) {
		if secret == (config.Secret{}) {
			return keyfile.Key{}, fmt.Errorf("the %s key: %w", role, errNoSecret)
		}
		key, err := keyfile.Load(scope, secret)
		if err != nil {
			return keyfile.Key{}, fmt.Errorf("the %s key: %w", role, err)
		}
		return key, nil
	}
	var keys workerKeys
	var err error
	if keys.operator, err = holderOf(read, "operator's", names.Operator, random); err != nil {
		return workerKeys{}, err
	}
	if keys.report, err = holderOf(read, "report", names.Report, random); err != nil {
		return workerKeys{}, err
	}
	if keys.report.PublicKey() == keys.operator.PublicKey() {
		return workerKeys{}, errSameKey
	}
	if keys.audit, err = read("audit", names.Audit); err != nil {
		return workerKeys{}, err
	}
	if keys.master, err = read("master", names.Master); err != nil {
		return workerKeys{}, err
	}
	if keys.evidence, err = read("evidence", names.Evidence); err != nil {
		return workerKeys{}, err
	}
	return keys, nil
}

// holderOf reads the signing key of role that secret names with read, and makes its holder, with random for its
// signatures, clearing the copy of the key's bytes it made the holder from.
func holderOf(read func(role string, secret config.Secret) (keyfile.Key, error), role string, secret config.Secret,
	random io.Reader) (*seal.LocalHolder, error) {
	key, err := read(role, secret)
	if err != nil {
		return nil, err
	}
	raw := key.Bytes()
	defer clear(raw)
	holder, err := seal.NewLocalHolder(raw, random)
	if err != nil {
		return nil, fmt.Errorf("the %s key: %w", role, err)
	}
	return holder, nil
}
