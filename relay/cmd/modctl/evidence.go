package main

import (
	"context"
	"flag"
	"io"
	"os"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/staff"
)

// parseEvidence reads evidence open: one piece of a case's evidence, by its reference, written to the new file -out
// names.
func parseEvidence(args []string) (order, error) {
	if len(args) == 0 || args[0] != "open" {
		return nil, errUsage(`evidence: "open", then its flags and arguments, is required`)
	}
	var out string
	rest, err := arguments("evidence open", args[1:], func(set *flag.FlagSet) {
		set.StringVar(&out, "out", "", "the file to write the evidence to, a file that isn't there yet")
	})
	switch {
	case err != nil:
		return nil, err
	case out == "":
		return nil, errUsage("evidence open: -out is required")
	case len(rest) != 2:
		return nil, errUsage("evidence open: a ticket number and a reference are required, and nothing more")
	}
	n, err := cases.ParseTicketNumber(rest[0])
	if err != nil {
		return nil, errUsage("evidence open: " + err.Error())
	}
	ref := cases.SealedRef(rest[1])
	return func(ctx context.Context, c modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		return openEvidence(ctx, c, client, stdout, n, ref, out)
	}, nil
}

// openEvidence writes the piece of the case numbered n's evidence that ref references to out, a new file only its
// owner may read: the material the worker opened, or a record sealed to the evidence key, opened here with the key's
// private half, which the configuration names. It reads that key, and makes the file, before it asks the worker, so
// neither fails after the worker has recorded the read; and it removes the file when it fails.
func openEvidence(ctx context.Context, c modctlConfig, client *staff.Client, stdout io.Writer, n cases.TicketNumber,
	ref cases.SealedRef, out string) error {
	var key *keyfile.Key
	if c.Evidence != "" {
		read, err := keyfile.LoadFile(c.Evidence)
		if err != nil {
			return err
		}
		key = &read
	}
	file, err := os.OpenFile(out, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	data, wasSealed, err := evidenceBytes(ctx, client, key, n, ref)
	if err == nil {
		_, err = file.Write(data)
	}
	if err == nil {
		err = file.Sync()
	}
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		_ = os.Remove(out)
		return err
	}
	if wasSealed {
		return said(stdout, "%s: evidence %s opened with the evidence key into %s", n, ref, out)
	}
	return said(stdout, "%s: evidence %s written to %s", n, ref, out)
}

// evidenceBytes asks the worker for the piece of the case numbered n's evidence that ref references, and gives its
// bytes, and whether it came sealed: the material the worker opened, or a record sealed to the evidence key, opened
// with key, the key's private half; noEvidenceKeyNamed when there's none to open it with.
func evidenceBytes(ctx context.Context, client *staff.Client, key *keyfile.Key, n cases.TicketNumber,
	ref cases.SealedRef) ([]byte, bool, error) {
	piece, err := client.Evidence(ctx, n, ref)
	switch {
	case err != nil:
		return nil, false, err
	case len(piece.Sealed) == 0:
		return piece.Material, false, nil
	case key == nil:
		return nil, true, noEvidenceKeyNamed
	}
	data, err := sealed.OpenRecord(*key, sealed.Record{Ref: sealed.Ref(piece.Ref), Kind: piece.Kind,
		At: time.Unix(piece.At, 0), Sealed: piece.Sealed})
	return data, true, err
}
