package main

import (
	"net/http"
	"net/netip"
	"reflect"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// budgets keeps the read budget the relay's connections spend (package budget), by the limits of the profile it
// serves by: one Budget for the limits a profile gives, which the profiles loaded after it share while they give the
// same, so what each network has spent outlives an edit to the rest of the profile. Limits that change start a new
// Budget, which the connections opened from then on spend, while those opened before keep spending the one they
// opened in, until they end.
//
// A relay that can't tell its clients' networks apart, with no front that gives their addresses, keeps no budget per
// network or site: every client comes from the host's own address, so those would pace them all together. What one
// connection may ask at once it bounds either way. Several goroutines may use it at once.
type budgets struct {
	keyer    ratelimit.Keyer
	now      func() time.Time
	networks bool // whether the relay tells its clients' networks apart

	lock    sync.Mutex
	limits  budget.Limits  // what current keeps
	current *budget.Budget // nil until the first connection opens
}

// newBudgets keeps budgets whose buckets keyer names, so they hold no client's address in clear, on the clock now;
// networks says whether the relay tells its clients' networks apart.
func newBudgets(keyer ratelimit.Keyer, now func() time.Time, networks bool) *budgets {
	return &budgets{keyer: keyer, now: now, networks: networks}
}

// open opens a connection from address in the budget of limits, a profile's, as budget.Budget's Open decides it: a
// connection, which the caller ends once it has closed, or the refusal. It returns what budget.New refused limits
// with, which the profile's check refused before it was served.
func (b *budgets) open(limits budget.Limits, address netip.Addr) (*budget.Connection, budget.Decision, error) {
	if !b.networks {
		limits.ConnectionsPerNetwork, limits.ConnectionsPerSite = 0, 0
		limits.ReadsPerNetwork, limits.ReadsPerSite = budget.Rate{}, budget.Rate{}
	}
	b.lock.Lock()
	defer b.lock.Unlock()
	if b.current == nil || !reflect.DeepEqual(limits, b.limits) {
		made, err := budget.New(limits, b.keyer, b.now)
		if err != nil {
			return nil, budget.Decision{}, err
		}
		b.limits, b.current = limits, made
	}
	connection, decision := b.current.Open(address)
	return connection, decision, nil
}

// clientAddress is the address r comes from, which the budgets per network and site count its connection in: the one
// the relay's front gives in header, as every request reaches the relay through its front, on the host; or, for a
// header that gives none, more than one, or a value that isn't an address, the zero Addr, which the budget counts as
// a network of its own, the strict reading. With no header, it's the connection's own address: the host's, as the
// relay listens on loopback alone.
func clientAddress(r *http.Request, header string) netip.Addr {
	if header == "" {
		at, err := netip.ParseAddrPort(r.RemoteAddr)
		if err != nil {
			return netip.Addr{}
		}
		return at.Addr().Unmap()
	}
	values := r.Header.Values(header)
	if len(values) != 1 {
		return netip.Addr{}
	}
	address, err := netip.ParseAddr(strings.TrimSpace(values[0]))
	if err != nil {
		return netip.Addr{}
	}
	return address.Unmap()
}

// fieldNameMarks are the marks an HTTP field's name may hold beside letters and digits (RFC 9110, section 5.6.2).
const fieldNameMarks = "!#$%&'*+-.^_`|~"

// isFieldName reports whether name is an HTTP field's name: one or more letters, digits and fieldNameMarks.
func isFieldName(name string) bool {
	for _, c := range []byte(name) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' ||
			strings.IndexByte(fieldNameMarks, c) >= 0) {
			return false
		}
	}
	return name != ""
}
