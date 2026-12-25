package bans

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
)

// ErrPepper is a pepper shorter than ShortestPepper.
const ErrPepper Error = "bans: a pepper shorter than 32 bytes"

// ShortestPepper is the fewest bytes a pepper holds: 32, as many as the hash gives.
const ShortestPepper = 32

// DeviceValue is the value a device entry bans a device by: HMAC-SHA-256 of the ID the device gives (an attestation
// key's ID, say), keyed with the operator's pepper, as 64 lowercase hex digits. A ban list never holds a device's ID,
// only this, so the file names no device to someone without the pepper; and every part that bans devices, given the
// same pepper, finds the same value. The pepper is a secret the operator keeps in a file of its own, read by the part
// that reads secrets, and passed here as a value; never log it, nor the ID. DeviceValue returns ErrPepper for a pepper
// shorter than ShortestPepper, and ErrValue for an empty ID.
func DeviceValue(pepper []byte, id string) (string, error) {
	if len(pepper) < ShortestPepper {
		return "", ErrPepper
	}
	if id == "" {
		return "", ErrValue
	}
	mac := hmac.New(sha256.New, pepper)
	mac.Write([]byte(id))
	return hex.EncodeToString(mac.Sum(nil)), nil
}
