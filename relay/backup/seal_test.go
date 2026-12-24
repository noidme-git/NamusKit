package backup_test

import (
	"bytes"
	"errors"
	"io"
	"testing"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// archive is n bytes that are the same on every run, standing for an archive a backup seals.
func archive(t *testing.T, n int) []byte {
	t.Helper()
	data := make([]byte, n)
	if _, err := io.ReadFull(testkit.Random("archive"), data); err != nil {
		t.Fatal(err)
	}
	return data
}

// The sealed form's parts, as the package's documentation gives them, for the tests that change or cut them.
const (
	headerSize = len("relay-backup 1\n") + 32 // the first line, then the encapsulated key
	frameHead  = 1 + 4                        // a part's flag, then its length
	tagSize    = 16                           // what sealing adds to each part
)

// isRefusal reports whether err is one of the refusals Open gives for bytes that don't open as a backup.
func isRefusal(err error) bool {
	return errors.Is(err, backup.ErrNotBackup) || errors.Is(err, backup.ErrDamaged) || errors.Is(err, backup.ErrCut)
}

func TestABackupOpensWithItsKeyAloneUnderItsName(t *testing.T) {
	public, private := keyPair(t)
	_, otherPrivate := keyPair(t)
	for _, size := range []int{0, 1, backup.ChunkSize - 1, backup.ChunkSize, backup.ChunkSize + 1,
		3*backup.ChunkSize + 5} {
		plain := archive(t, size)
		sealed, err := backup.Seal(public, "20261224T020000Z.backup", plain)
		if err != nil {
			t.Fatalf("%d bytes: %v", size, err)
		}
		if size >= 16 && bytes.Contains(sealed, plain[:16]) {
			t.Errorf("%d bytes: the sealed backup holds the archive's bytes as they are", size)
		}
		var opened bytes.Buffer
		if err := backup.Open(private, "20261224T020000Z.backup", bytes.NewReader(sealed), &opened); err != nil {
			t.Fatalf("%d bytes: opening with the private half: %v", size, err)
		}
		if !bytes.Equal(opened.Bytes(), plain) {
			t.Errorf("%d bytes: opened %d bytes that aren't the archive", size, opened.Len())
		}

		var other bytes.Buffer
		err = backup.Open(otherPrivate, "20261224T020000Z.backup", bytes.NewReader(sealed), &other)
		if !errors.Is(err, backup.ErrDamaged) || other.Len() != 0 {
			t.Errorf("%d bytes: another key's private half gave %d bytes and %v, want none and ErrDamaged", size,
				other.Len(), err)
		}
		var renamed bytes.Buffer
		err = backup.Open(private, "20261225T020000Z.backup", bytes.NewReader(sealed), &renamed)
		if !errors.Is(err, backup.ErrDamaged) || renamed.Len() != 0 {
			t.Errorf("%d bytes: under another name gave %d bytes and %v, want none and ErrDamaged", size,
				renamed.Len(), err)
		}
	}
}

func TestAChangedByteIsRefused(t *testing.T) {
	public, private := keyPair(t)
	plain := archive(t, 2*backup.ChunkSize+10)
	sealed, err := backup.Seal(public, "b", plain)
	if err != nil {
		t.Fatal(err)
	}
	// Every byte of the header and of each part's flag and length, and the first, a middle and the last byte of
	// each part's sealed bytes.
	var places []int
	for i := range headerSize {
		places = append(places, i)
	}
	for start := headerSize; start < len(sealed); {
		length := int(sealed[start+1])<<24 | int(sealed[start+2])<<16 | int(sealed[start+3])<<8 | int(sealed[start+4])
		for i := range frameHead {
			places = append(places, start+i)
		}
		body := start + frameHead
		places = append(places, body, body+length/2, body+length-1)
		start = body + length
	}
	for _, place := range places {
		changed := bytes.Clone(sealed)
		changed[place] ^= 0x01
		err := backup.Open(private, "b", bytes.NewReader(changed), io.Discard)
		if !isRefusal(err) {
			t.Errorf("byte %d changed: %v, want a refusal", place, err)
		}
	}
}

func TestABackupCutShortIsRefused(t *testing.T) {
	public, private := keyPair(t)
	plain := archive(t, 2*backup.ChunkSize+10)
	sealed, err := backup.Seal(public, "b", plain)
	if err != nil {
		t.Fatal(err)
	}
	// Each part's end but the last, where a cut leaves only whole parts, and a byte into each part.
	first := headerSize + frameHead + backup.ChunkSize + tagSize
	second := first + frameHead + backup.ChunkSize + tagSize
	for _, length := range []int{0, 10, headerSize, headerSize + 1, first, first + 1, second, second + 3,
		len(sealed) - 1} {
		err := backup.Open(private, "b", bytes.NewReader(sealed[:length]), io.Discard)
		if !errors.Is(err, backup.ErrCut) {
			t.Errorf("cut to %d of %d bytes: %v, want ErrCut", length, len(sealed), err)
		}
	}
}

func TestBytesAfterTheLastPartAreRefused(t *testing.T) {
	public, private := keyPair(t)
	sealed, err := backup.Seal(public, "b", archive(t, 100))
	if err != nil {
		t.Fatal(err)
	}
	err = backup.Open(private, "b", bytes.NewReader(append(sealed, 0)), io.Discard)
	if !errors.Is(err, backup.ErrDamaged) {
		t.Errorf("a byte after the last part: %v, want ErrDamaged", err)
	}
}

func TestAFileThatHoldsNoKeyIsRefused(t *testing.T) {
	_, private := keyPair(t)
	sealedBy, _ := keyPair(t)
	sealed, err := backup.Seal(sealedBy, "b", archive(t, 10))
	if err != nil {
		t.Fatal(err)
	}
	for name, text := range map[string]string{
		"too short":       "abcd\n",
		"not hex":         "zz" + string(bytes.Repeat([]byte("ab"), 31)) + "\n",
		"two newlines":    string(bytes.Repeat([]byte("ab"), 32)) + "\n\n",
		"a point of zero": string(bytes.Repeat([]byte("00"), 32)) + "\n",
	} {
		if _, err := backup.Seal(keyFile(t, text), "b", nil); !errors.Is(err, backup.ErrKey) {
			t.Errorf("sealing to a key file %s: %v, want ErrKey", name, err)
		}
		if name == "a point of zero" {
			continue // a private key of zeros is a key; it opens nothing sealed to another
		}
		if err := backup.Open(keyFile(t, text), "b", bytes.NewReader(sealed), io.Discard); !errors.Is(err,
			backup.ErrKey) {
			t.Errorf("opening with a key file %s: %v, want ErrKey", name, err)
		}
	}
	if err := backup.Open(private, "b", bytes.NewReader(append([]byte("not a backup\n"), sealed...)),
		io.Discard); !errors.Is(err, backup.ErrNotBackup) {
		t.Errorf("bytes that don't start as a backup: %v, want ErrNotBackup", err)
	}
}
