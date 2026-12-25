package gate

import (
	"net/netip"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
)

// Bans is what the gate reads of a relay's ban list (package bans): a connection from a banned network is closed, and
// a login as a banned key, or from a banned device, is refused. The list's other entries leave connections and logins
// alone: a ban of an address, an event or a blob, a hold, and a key's vanishing, which refuses only the events it dated
// before it vanished. They're for the list's other readers: ServeFilter drops the events they name on their way to a
// connection, and the relay behind the gate and a blob server read them for what's written to them. WritePolicy,
// which decides who writes, doesn't read the list.
type Bans struct {
	// List is the ban list in force; nil bans nothing.
	List *bans.List
}

// Closes reports whether the gate closes a connection from address at now: one in a network the list bans then, an
// IPv4 address mapped into IPv6 as the IPv4 address it maps.
func (b Bans) Closes(address netip.Addr, now time.Time) bool {
	if b.List == nil || !address.IsValid() {
		return false
	}
	_, banned := b.List.Match(bans.Network, address.Unmap().String(), now)
	return banned
}

// Login is the refusal of a login as key, a public key as 64 lowercase hex digits, at now, from a connection whose
// attestation names device, as the keyed hash package bans' DeviceValue gives, or "" for a connection with none:
// LoginBanned when the list bans the key or the device then.
func (b Bans) Login(key, device string, now time.Time) (Refusal, bool) {
	if b.List == nil {
		return "", false
	}
	if _, banned := b.List.Match(bans.Key, key, now); banned {
		return LoginBanned, true
	}
	if device == "" {
		return "", false
	}
	if _, banned := b.List.Match(bans.Device, device, now); banned {
		return LoginBanned, true
	}
	return "", false
}
