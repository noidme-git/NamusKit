package bans_test

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
)

// pepper is a pepper for the tests: 32 bytes.
func pepper() []byte {
	return bytes.Repeat([]byte{0x5a}, 32)
}

func TestDeviceValueIsAKeyedHash(t *testing.T) {
	// RFC 4231, section 4.7 (test case 6): HMAC-SHA-256 with a key longer than SHA-256's block.
	key := bytes.Repeat([]byte{0xaa}, 131)
	got, err := bans.DeviceValue(key, "Test Using Larger Than Block-Size Key - Hash Key First")
	if want := "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"; err != nil || got != want {
		t.Errorf("DeviceValue: %q, %v; want RFC 4231's %q", got, err, want)
	}

	id := "kQ2uZr1x8yC0pB7mW3vN9sT4eH6jL5aD0fG2iK8oU1Q="
	value, err := bans.DeviceValue(pepper(), id)
	if err != nil {
		t.Fatal(err)
	}
	again, _ := bans.DeviceValue(pepper(), id)
	other, _ := bans.DeviceValue(bytes.Repeat([]byte{0x5b}, 32), id)
	if again != value || other == value {
		t.Errorf("the value isn't the same for one pepper, or is for two")
	}
}

func TestTheRawDeviceIDNeverAppearsInALine(t *testing.T) {
	id := "kQ2uZr1x8yC0pB7mW3vN9sT4eH6jL5aD0fG2iK8oU1Q="
	value, err := bans.DeviceValue(pepper(), id)
	if err != nil {
		t.Fatal(err)
	}
	data, err := bans.Parse(nil).Append(entry(bans.Device, value, "device.abuse", 0))
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := base64.StdEncoding.DecodeString(id)
	snapshot, err := bans.Parse(data).Snapshot(day)
	if err != nil {
		t.Fatal(err)
	}
	for _, written := range [][]byte{data, snapshot} {
		for _, form := range []string{id, strings.TrimRight(id, "="), hex.EncodeToString(raw),
			base64.RawURLEncoding.EncodeToString(raw)} {
			if bytes.Contains(written, []byte(form)) {
				t.Errorf("a line holds the device's ID, as %q", form)
			}
		}
	}
	if _, banned := bans.Parse(data).Match(bans.Device, value, day); !banned {
		t.Errorf("the device isn't banned by its value")
	}

	written, err := bans.Parse(nil).Append(entry(bans.Device, id, "device.abuse", 0))
	if !errors.Is(err, bans.ErrValue) || written != nil {
		t.Errorf("Append of the raw ID: %q, %v; want %v", written, err, bans.ErrValue)
	}
	if err != nil && strings.Contains(err.Error(), id) {
		t.Errorf("the error %q repeats the ID", err)
	}
}

func TestDeviceValueRefuses(t *testing.T) {
	tests := []struct {
		name   string
		pepper []byte
		id     string
		want   error
	}{
		{"no pepper", nil, "device", bans.ErrPepper},
		{"a pepper shorter than 32 bytes", bytes.Repeat([]byte{1}, 31), "device", bans.ErrPepper},
		{"no ID", pepper(), "", bans.ErrValue},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if value, err := bans.DeviceValue(test.pepper, test.id); !errors.Is(err, test.want) || value != "" {
				t.Errorf("DeviceValue: %q, %v; want %v", value, err, test.want)
			}
		})
	}
}
