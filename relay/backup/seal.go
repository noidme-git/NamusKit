package backup

import (
	"bytes"
	"crypto/ecdh"
	"crypto/hpke"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"

	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrKey is a key file that doesn't hold a backup key's half: 32 bytes as 64 hex digits, and a newline, or a
	// public half nothing can be sealed to, a point of small order such as zero. It never quotes the file.
	ErrKey Error = "backup: a key file that doesn't hold a backup key's half"
	// ErrNotBackup is bytes that don't start as a sealed backup does.
	ErrNotBackup Error = "backup: not a sealed backup"
	// ErrDamaged is a backup that doesn't open: sealed to another key, opened under another name, or changed.
	ErrDamaged Error = "backup: a backup that doesn't open with this key under this name"
	// ErrCut is a backup that ends before its last part.
	ErrCut Error = "backup: a backup cut short"
)

// The sealed form's constants, as the package's documentation gives them.
const (
	sealedLine = "relay-backup 1\n"
	chunkSize  = 64 << 10
	encSize    = 32
	tagSize    = 16
	frameHead  = 1 + 4
	moreFlag   = 0
	lastFlag   = 1
)

// The suite a backup is sealed with: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and AES-256-GCM.
func suiteKEM() hpke.KEM   { return hpke.DHKEM(ecdh.X25519()) }
func suiteKDF() hpke.KDF   { return hpke.HKDFSHA256() }
func suiteAEAD() hpke.AEAD { return hpke.AES256GCM() }

// info is what a backup's context is bound to: its form's version and its name.
func info(name string) []byte {
	return []byte("relay-backup 1\x00" + name)
}

// publicKey reads the backup key's public half from its key file, and seals to it once, throwing that away, to know
// a backup can be.
func publicKey(key keyfile.Key) (hpke.PublicKey, error) {
	raw, err := keyBytes(key)
	if err != nil {
		return nil, err
	}
	public, err := suiteKEM().NewPublicKey(raw)
	if err != nil {
		return nil, ErrKey
	}
	if _, _, err := hpke.NewSender(public, suiteKDF(), suiteAEAD(), nil); err != nil {
		return nil, ErrKey
	}
	return public, nil
}

// keyBytes reads a key file's 32 bytes, written as 64 hex digits and a newline.
func keyBytes(key keyfile.Key) ([]byte, error) {
	held := key.Bytes()
	defer clear(held)
	digits := bytes.TrimSuffix(held, []byte("\n"))
	if len(digits) != hex.EncodedLen(32) {
		return nil, ErrKey
	}
	raw := make([]byte, 32)
	if _, err := hex.Decode(raw, digits); err != nil {
		clear(raw)
		return nil, ErrKey
	}
	return raw, nil
}

// sealer seals what's written to it, in parts, to a backup key, writing the sealed form as it goes. Close seals the
// last part.
type sealer struct {
	to      io.Writer
	context *hpke.Sender
	part    []byte
}

// newSealer begins a backup named name, sealed to public, writing its first line and encapsulated key to to.
func newSealer(public hpke.PublicKey, name string, to io.Writer) (*sealer, error) {
	enc, context, err := hpke.NewSender(public, suiteKDF(), suiteAEAD(), info(name))
	if err != nil {
		return nil, ErrKey
	}
	if _, err := io.WriteString(to, sealedLine); err != nil {
		return nil, err
	}
	if _, err := to.Write(enc); err != nil {
		return nil, err
	}
	return &sealer{to: to, context: context, part: make([]byte, 0, chunkSize)}, nil
}

// Write seals data, a part at a time, as each part fills.
func (s *sealer) Write(data []byte) (int, error) {
	written := 0
	for len(data) > 0 {
		if len(s.part) == chunkSize {
			if err := s.seal(moreFlag); err != nil {
				return written, err
			}
		}
		n := copy(s.part[len(s.part):chunkSize], data)
		s.part, data, written = s.part[:len(s.part)+n], data[n:], written+n
	}
	return written, nil
}

// Close seals the last part: what's left, which may be nothing.
func (s *sealer) Close() error {
	return s.seal(lastFlag)
}

// seal seals the part with its flag, writes it, and begins the next.
func (s *sealer) seal(flag byte) error {
	sealed, err := s.context.Seal([]byte{flag}, s.part)
	if err != nil {
		return err
	}
	head := [frameHead]byte{flag}
	binary.BigEndian.PutUint32(head[1:], uint32(len(sealed)))
	if _, err := s.to.Write(head[:]); err != nil {
		return err
	}
	if _, err := s.to.Write(sealed); err != nil {
		return err
	}
	s.part = s.part[:0]
	return nil
}

// Open opens a backup named name, sealed, with the private half of the backup key it was sealed to, and writes its
// archive to plain, a part at a time as each opens. A backup that doesn't open whole stops at the first part that
// doesn't, so plain may hold the parts before it: a caller keeps what Open wrote only when it returns nil. It returns
// ErrKey for a key file that doesn't hold a key; ErrNotBackup for bytes that don't start as a backup; ErrDamaged for
// a backup sealed to another key, under another name, or changed; and ErrCut for one that ends before its last part.
func Open(key keyfile.Key, name string, sealed io.Reader, plain io.Writer) error {
	raw, err := keyBytes(key)
	defer clear(raw)
	if err != nil {
		return err
	}
	private, err := suiteKEM().NewPrivateKey(raw)
	if err != nil {
		return ErrKey
	}
	head := make([]byte, len(sealedLine)+encSize)
	if n, err := io.ReadFull(sealed, head); err != nil {
		if !bytes.HasPrefix([]byte(sealedLine), head[:min(n, len(sealedLine))]) {
			return ErrNotBackup
		}
		return cutOr(err)
	}
	if string(head[:len(sealedLine)]) != sealedLine {
		return ErrNotBackup
	}
	context, err := hpke.NewRecipient(head[len(sealedLine):], private, suiteKDF(), suiteAEAD(), info(name))
	if err != nil {
		return ErrDamaged
	}
	part := make([]byte, chunkSize+tagSize)
	for {
		var frame [frameHead]byte
		if _, err := io.ReadFull(sealed, frame[:]); err != nil {
			return cutOr(err)
		}
		flag, length := frame[0], binary.BigEndian.Uint32(frame[1:])
		if flag != moreFlag && flag != lastFlag || length < tagSize || length > chunkSize+tagSize {
			return ErrDamaged
		}
		if _, err := io.ReadFull(sealed, part[:length]); err != nil {
			return cutOr(err)
		}
		opened, err := context.Open([]byte{flag}, part[:length])
		if err != nil || flag == moreFlag && len(opened) != chunkSize {
			return ErrDamaged
		}
		if _, err := plain.Write(opened); err != nil {
			return err
		}
		if flag == lastFlag {
			break
		}
	}
	switch _, err := io.ReadFull(sealed, make([]byte, 1)); {
	case err == nil:
		return ErrDamaged
	case err != io.EOF:
		return err
	}
	return nil
}

// cutOr is ErrCut for a read that ended early, and the read's own error for any other.
func cutOr(err error) error {
	if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
		return ErrCut
	}
	return err
}
