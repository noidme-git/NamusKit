package ratelimit_test

import (
	"net/netip"
	"testing"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Networks gives an IPv6 address's /64 and /48, and an IPv4 address as both, reading an IPv4 address mapped into
// IPv6 as IPv4. The addresses are from the ranges kept for documentation.
func TestNetworks(t *testing.T) {
	tests := []struct {
		name       string
		addr       netip.Addr
		home, site string
	}{
		{"IPv6", netip.MustParseAddr("2001:db8:1234:5678:9abc:def0:1:2"), "2001:db8:1234:5678::/64", "2001:db8:1234::/48"},
		{"IPv6, another address in the home", netip.MustParseAddr("2001:db8:1234:5678::ffff"), "2001:db8:1234:5678::/64",
			"2001:db8:1234::/48"},
		{"IPv6, another home on the site", netip.MustParseAddr("2001:db8:1234:9999::1"), "2001:db8:1234:9999::/64",
			"2001:db8:1234::/48"},
		{"IPv6 with a zone", netip.MustParseAddr("fe80::1:2:3:4%en0"), "fe80::/64", "fe80::/48"},
		{"IPv4", netip.MustParseAddr("192.0.2.17"), "192.0.2.17/32", "192.0.2.17/32"},
		{"IPv4 mapped into IPv6", netip.MustParseAddr("::ffff:192.0.2.17"), "192.0.2.17/32", "192.0.2.17/32"},
		{"IPv4, its neighbour", netip.MustParseAddr("192.0.2.18"), "192.0.2.18/32", "192.0.2.18/32"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			home, site := ratelimit.Networks(test.addr)
			if want := netip.MustParsePrefix(test.home); home != want {
				t.Errorf("home = %v, want %v", home, want)
			}
			if want := netip.MustParsePrefix(test.site); site != want {
				t.Errorf("site = %v, want %v", site, want)
			}
		})
	}
	t.Run("not an address", func(t *testing.T) {
		if home, site := ratelimit.Networks(netip.Addr{}); home.IsValid() || site.IsValid() {
			t.Fatalf("Networks of the zero address = %v, %v; want two zero prefixes", home, site)
		}
	})
}
