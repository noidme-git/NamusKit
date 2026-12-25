package main

import (
	"errors"
	"io/fs"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheKeysAreReadFromTheFilesTheirSecretsName: each of the worker's keys comes from the file the instance's
// secrets give the name the profile writes, and the two signing roles hold the keys their files hold.
func TestTheKeysAreReadFromTheFilesTheirSecretsName(t *testing.T) {
	secrets := writeKeyFiles(t, t.TempDir(), testKeyFiles(), nil)
	keys, err := loadKeys(config.Scope{Secrets: secrets}, testKeyNames(t), testkit.Random("keys"))
	if err != nil {
		t.Fatalf("loadKeys: %v", err)
	}
	if got, want := keys.operator.PublicKey(), sealtest.NewHolder(operatorSeed).PublicKey(); got != want {
		t.Errorf("the operator's key is %s; want %s, its file's", got, want)
	}
	if got, want := keys.report.PublicKey(), sealtest.NewHolder(reportSeed).PublicKey(); got != want {
		t.Errorf("the report key is %s; want %s, its file's", got, want)
	}
	for name, key := range map[string]keyfile.Key{"audit": keys.audit, "master": keys.master,
		"evidence": keys.evidence} {
		if len(key.Bytes()) == 0 {
			t.Errorf("the %s key holds nothing", name)
		}
	}
}

// TestAKeyFileOthersMayReadIsRefused: a key file its group or others may read or write, or that may be run, is
// refused, whichever of the five keys it holds, so the worker never starts on a secret someone else may read; the
// refusal names the file, never what it holds.
func TestAKeyFileOthersMayReadIsRefused(t *testing.T) {
	tests := []struct {
		secret string
		mode   fs.FileMode
	}{
		{operatorSecret, 0o640},
		{reportSecret, 0o604},
		{auditSecret, 0o620},
		{masterSecret, 0o644},
		{evidenceSecret, 0o700},
	}
	for _, tc := range tests {
		t.Run(tc.secret, func(t *testing.T) {
			secrets := writeKeyFiles(t, t.TempDir(), testKeyFiles(), map[string]fs.FileMode{tc.secret: tc.mode})
			_, err := loadKeys(config.Scope{Secrets: secrets}, testKeyNames(t), testkit.Random("keys"))
			if !errors.Is(err, keyfile.ErrMode) {
				t.Fatalf("loadKeys with the %s file in mode %o = %v; want keyfile.ErrMode", tc.secret, tc.mode, err)
			}
			if !strings.Contains(err.Error(), secrets[tc.secret]) {
				t.Errorf("the refusal %q doesn't name the file", err)
			}
			for _, file := range testKeyFiles() {
				if strings.Contains(err.Error(), strings.TrimSpace(string(file.contents))) {
					t.Errorf("the refusal %q holds the %s file's contents", err, file.secret)
				}
			}
		})
	}
}

// TestEachKeyIsNamedBySecretAlone: a key the profile names with no secret, or with a secret the instance doesn't
// map to a file, is refused, so no key is ever taken from anywhere but the file its secret names.
func TestEachKeyIsNamedBySecretAlone(t *testing.T) {
	tests := []struct {
		name   string
		change func(names *keyNames)
		want   error
	}{
		{"no secret for the operator's key", func(n *keyNames) { n.Operator = config.Secret{} }, errNoSecret},
		{"no secret for the report key", func(n *keyNames) { n.Report = config.Secret{} }, errNoSecret},
		{"no secret for the evidence key", func(n *keyNames) { n.Evidence = config.Secret{} }, errNoSecret},
		{"a secret the instance doesn't map", func(n *keyNames) { n.Audit = secretNamed(t, "elsewhere") },
			config.UnknownSecret},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			secrets := writeKeyFiles(t, t.TempDir(), testKeyFiles(), nil)
			names := testKeyNames(t)
			tc.change(&names)
			if _, err := loadKeys(config.Scope{Secrets: secrets}, names, testkit.Random("keys")); !errors.Is(err,
				tc.want) {
				t.Fatalf("loadKeys = %v; want %v", err, tc.want)
			}
		})
	}
}

// TestTheReportKeyIsntTheOperators: the key reports come to and the operator's key are two (AR2): a report key that
// is the operator's is refused, so a mailbox that leaks gives up one role, not both.
func TestTheReportKeyIsntTheOperators(t *testing.T) {
	files := testKeyFiles()
	for index := range files {
		if files[index].secret == reportSecret {
			files[index].contents = hexLine(nostrtest.SecretKey(operatorSeed))
		}
	}
	secrets := writeKeyFiles(t, t.TempDir(), files, nil)
	if _, err := loadKeys(config.Scope{Secrets: secrets}, testKeyNames(t), testkit.Random("keys")); !errors.Is(err,
		errSameKey) {
		t.Fatalf("loadKeys with one key for both roles = %v; want errSameKey", err)
	}
}
