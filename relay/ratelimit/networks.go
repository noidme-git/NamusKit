package ratelimit

import "net/netip"

// Networks gives the networks an address belongs to, as rate limits count them: an IPv6 address's /64, which one
// home gets, and its /48, which one site gets. An IPv4 address is both, as one address is often all a home has. An
// IPv4 address mapped into IPv6 counts as IPv4, and a zone is dropped. An address that isn't valid gives two zero
// prefixes.
func Networks(addr netip.Addr) (home, site netip.Prefix) {
	addr = addr.Unmap().WithZone("")
	switch {
	case addr.Is4():
		home = netip.PrefixFrom(addr, 32)
		return home, home
	case addr.Is6():
		home, _ = addr.Prefix(64)
		site, _ = addr.Prefix(48)
		return home, site
	}
	return netip.Prefix{}, netip.Prefix{}
}
