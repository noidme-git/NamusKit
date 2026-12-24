package gate_test

import (
	"net/netip"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/gate"
)

// banDay is the date the tests' bans are made on.
var banDay = time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)

// ban is an entry banning value, of subject, made at banDay plus at.
func ban(subject bans.Subject, value string, at time.Duration) bans.Entry {
	return bans.Entry{Subject: subject, Value: value, Why: "spam.repeat", Ticket: "T-1", At: banDay.Add(at)}
}

// banList is the list a ban file of entries, appended in that order, gives; it fails the test on any problem.
func banList(t *testing.T, entries ...bans.Entry) *bans.List {
	t.Helper()
	data, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	list := bans.Parse(data)
	if problems := list.Problems(); len(problems) != 0 {
		t.Fatalf("Parse of what Append wrote: %v", problems)
	}
	return list
}

func TestBans(t *testing.T) {
	pepper := []byte(strings.Repeat("p", bans.ShortestPepper))
	device := func(id string) string {
		value, err := bans.DeviceValue(pepper, id)
		if err != nil {
			t.Fatalf("DeviceValue: %v", err)
		}
		return value
	}
	lifted := ban(bans.Key, tag, 2*time.Hour)
	lifted.Lift = true
	lapsing := ban(bans.Key, operator, time.Hour)
	lapsing.Until = banDay.Add(3 * time.Hour)
	list := banList(t,
		ban(bans.Key, own, 0),
		ban(bans.Network, "2001:db8:1::/48", 0),
		ban(bans.Network, "192.0.2.0/24", 0),
		ban(bans.Address, "30402:"+other+":bike", 0),
		ban(bans.Event, id, 0),
		ban(bans.Hash, strings.Repeat("9", 64), 0),
		ban(bans.Vanished, other, 0),
		ban(bans.Device, device("device-1"), 0),
		ban(bans.Held, strings.Repeat("8", 64), 0),
		ban(bans.Key, tag, time.Hour),
		lifted,
		lapsing,
	)
	later := banDay.Add(2 * time.Hour)
	gateBans := gate.Bans{List: list}

	logins := []struct {
		name   string
		key    string
		device string
		at     time.Time
		want   gate.Refusal // "" for none
	}{
		{"a banned key's login", own, "", later, gate.LoginBanned},
		{"a banned key's login, from a device no one banned", own, device("device-2"), later, gate.LoginBanned},
		{"a banned device's login", other, device("device-1"), later, gate.LoginBanned},
		{"a login from a device no one banned", other, device("device-2"), later, ""},
		{"a login with no attestation", other, "", later, ""},
		{"a vanished key logs in: only its earlier events are refused", other, "", later, ""},
		{"an address, an event, a blob and a hold leave logins alone", other, "", later, ""},
		{"a lifted ban's key", tag, "", later, ""},
		{"a key before its ban lapses", operator, "", later, gate.LoginBanned},
		{"a key after its ban lapses", operator, "", banDay.Add(3 * time.Hour), ""},
	}
	for _, test := range logins {
		t.Run(test.name, func(t *testing.T) {
			got, refused := gateBans.Login(test.key, test.device, test.at)
			if got != test.want || refused != (test.want != "") {
				t.Errorf("Login = %q, %v; want %q", got, refused, test.want)
			}
		})
	}

	connections := []struct {
		name    string
		address string
		want    bool
	}{
		{"an IPv6 address in a banned network", "2001:db8:1:2::5", true},
		{"an IPv6 address beside it", "2001:db8:2::1", false},
		{"an IPv4 address in a banned network", "192.0.2.9", true},
		{"the same, mapped into IPv6", "::ffff:192.0.2.9", true},
		{"an IPv4 address beside it", "198.51.100.1", false},
	}
	for _, test := range connections {
		t.Run(test.name, func(t *testing.T) {
			if got := gateBans.Closes(netip.MustParseAddr(test.address), later); got != test.want {
				t.Errorf("Closes = %v; want %v", got, test.want)
			}
		})
	}

	t.Run("no list bans nothing", func(t *testing.T) {
		if refusal, refused := (gate.Bans{}).Login(own, device("device-1"), later); refused {
			t.Errorf("Login = %q; want none", refusal)
		}
		if (gate.Bans{}).Closes(netip.MustParseAddr("192.0.2.9"), later) {
			t.Error("Closes = true; want false")
		}
	})
}
