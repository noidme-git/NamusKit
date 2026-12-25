package main

import (
	"net/http"
	"net/http/httptest"
	"net/http/httputil"
	"net/netip"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// clientHeader is the header the tests' front gives each client's address in.
const clientHeader = "x-client-address"

// budgetProfile is the test profile with the read budget limits gives, beside its maxLimit of 3.
func budgetProfile(t *testing.T, limits map[string]any) map[string]any {
	t.Helper()
	edited := testProfile(t)
	limits["maxLimit"] = 3
	edited["budget"] = limits
	return edited
}

// dialFrom opens a connection to the relay through a front, as a gate or a tunnel brings each client to the relay on
// the host, which gives the relay address as the client's in the relay's client header. The client ends it when the
// test ends.
func (l *live) dialFrom(address string) *ws.Conn {
	l.t.Helper()
	relay, err := url.Parse(l.url)
	if err != nil {
		l.t.Fatal(err)
	}
	front := httptest.NewServer(&httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(&url.URL{Scheme: "http", Host: relay.Host})
		r.Out.Header.Set(clientHeader, address)
	}})
	l.t.Cleanup(front.Close)
	conn, err := ws.Dial(l.t.Context(), "ws://"+front.Listener.Addr().String()+route,
		ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}})
	if err != nil {
		l.t.Fatal(err)
	}
	l.t.Cleanup(func() { _ = conn.Close(ws.NormalClosure, "", time.Now().Add(ws.DefaultCloseWait)) })
	return conn
}

// askAll sends each message on conn, and checks the relay answers it with its replies.
func askAll(t *testing.T, conn *ws.Conn, exchanges []exchange) {
	t.Helper()
	for _, x := range exchanges {
		send(t, conn, ws.Text, x.message)
		if got := receive(t, conn, len(x.replies)); !slices.Equal(got, x.replies) {
			t.Errorf("%s\n got %q\nwant %q", x.message, got, x.replies)
		}
	}
}

// TestAReadOverItsBudgetIsRefused: a read over the profile's budget is refused, restricted for one that asks too
// much at once, and rate-limited, with the wait, for one from a network that has spent its reads; another network
// reads from its own budget, and the budget refills as the clock moves on.
func TestAReadOverItsBudgetIsRefused(t *testing.T) {
	w := newWorldWith(t, budgetProfile(t, map[string]any{"filtersPerRequest": 2, "valuesPerFilter": 3,
		"readsPerNetwork": map[string]any{"count": 2, "per": "20s"}}))
	l := serveBehind(t, w, w.clock, clientHeader)
	conn := l.dialFrom("192.0.2.1")
	askAll(t, conn, []exchange{
		{message: `["REQ","q1",{"search":"drill"},{"search":"saw"},{"search":"bench"}]`,
			replies: []string{`["CLOSED","q1","restricted: too many filters in one request [budget.filters]"]`}},
		{message: `["COUNT","c1",{"search":"drill","kinds":[30402],"#t":["a","b","c"]}]`,
			replies: []string{`["CLOSED","c1","restricted: too many values in one filter [budget.values]"]`}},
		// Neither refusal spent one of the network's two reads.
		{message: `["COUNT","c2",{"search":"drill"}]`, replies: []string{`["COUNT","c2",{"count":3}]`}},
		{message: `["REQ","q2",{"search":"lathe"}]`, replies: []string{`["EOSE","q2"]`}},
		{message: `["REQ","q3",{"search":"lathe"}]`, replies: []string{
			`["CLOSED","q3","rate-limited: reading too fast from this network [budget.reads retry=10]"]`}},
		{message: `["COUNT","c3",{"search":"drill"}]`, replies: []string{
			`["CLOSED","c3","rate-limited: reading too fast from this network [budget.reads retry=10]"]`}},
	})
	askAll(t, l.dialFrom("198.51.100.7"), []exchange{
		{message: `["REQ","q4",{"search":"lathe"}]`, replies: []string{`["EOSE","q4"]`}},
	})
	w.clock.Advance(10 * time.Second)
	askAll(t, conn, []exchange{
		{message: `["REQ","q5",{"search":"lathe"}]`, replies: []string{`["EOSE","q5"]`}},
	})
	// It counts each refusal by its rule, and what it served.
	for name, want := range map[string]int{"refused.budget.filters": 1, "refused.budget.values": 1,
		"refused.budget.reads": 2, "requests": 3, "counted": 1, "connections": 2} {
		if got := l.counted.count(name); got != want {
			t.Errorf("%s counts %d, want %d", name, got, want)
		}
	}
}

// TestAConnectionOverItsNetworksBudgetIsRefused: a connection from a network that holds as many open as the
// profile's budget lets it is told why, and closed; one from another network is taken, and a connection that ends
// frees its network's place.
func TestAConnectionOverItsNetworksBudgetIsRefused(t *testing.T) {
	w := newWorldWith(t, budgetProfile(t, map[string]any{"connectionsPerNetwork": 1}))
	l := serveBehind(t, w, w.clock, clientHeader)
	first := l.dialFrom("2001:db8:1:2::1")
	count := exchange{message: `["COUNT","c",{"search":"drill"}]`, replies: []string{`["COUNT","c",{"count":3}]`}}
	askAll(t, first, []exchange{count})      // answered: the relay has opened it in its budget
	refused := l.dialFrom("2001:db8:1:2::2") // the same /64
	if got := receive(t, refused, 1); !slices.Equal(got,
		[]string{`["NOTICE","restricted: too many connections from this network [budget.connections]"]`}) {
		t.Errorf("got %q", got)
	}
	if _, _, err := refused.Read(); !isClose(err, ws.PolicyViolation) {
		t.Errorf("got %v, want a close for a policy violation", err)
	}
	if got := l.counted.count("refused.budget.connections"); got != 1 {
		t.Errorf("refused.budget.connections counts %d, want 1", got)
	}
	other := l.dialFrom("2001:db8:1:3::1") // another /64
	askAll(t, other, []exchange{count})
	limits := w.store.generation().profile.limits
	again := netip.MustParseAddr("2001:db8:1:2::3")
	if _, decision, err := l.budgets.open(limits, again); err != nil || decision.Refusal != budget.TooManyConnections {
		t.Errorf("while the first is open: %+v, %v; want too many connections", decision, err)
	}
	// The relay stops once each connection has ended: the first's place is free.
	for _, conn := range []*ws.Conn{first, other} {
		if err := conn.Close(ws.NormalClosure, "", time.Now().Add(ws.DefaultCloseWait)); err != nil {
			t.Fatal(err)
		}
	}
	l.cancel()
	if err := l.served(); err != nil {
		t.Fatal(err)
	}
	if _, decision, err := l.budgets.open(limits, again); err != nil || decision.Refusal != "" {
		t.Errorf("once the first has ended: %+v, %v; want it taken", decision, err)
	}
}

// TestARelayThatCantTellItsClientsNetworksApartKeepsNoBudgetPerNetwork: with no front that gives each client's
// address, every client comes from the host's own, so the budgets per network and site, which would pace them all
// together, are off; what one connection may ask at once is still bounded.
func TestARelayThatCantTellItsClientsNetworksApartKeepsNoBudgetPerNetwork(t *testing.T) {
	w := newWorldWith(t, budgetProfile(t, map[string]any{"connectionsPerNetwork": 1, "connectionsPerSite": 1,
		"filtersPerRequest": 1, "readsPerNetwork": map[string]any{"count": 1, "per": "20s"},
		"readsPerSite": map[string]any{"count": 1, "per": "20s"}}))
	l := serveWorld(t, w, w.clock)
	count := exchange{message: `["COUNT","c",{"search":"drill"}]`, replies: []string{`["COUNT","c",{"count":3}]`}}
	for _, conn := range []*ws.Conn{l.dial(), l.dial()} {
		askAll(t, conn, []exchange{count, count, {message: `["REQ","q",{"search":"drill"},{"search":"saw"}]`,
			replies: []string{`["CLOSED","q","restricted: too many filters in one request [budget.filters]"]`}}})
	}
}

func TestAClientsAddressIsTheOneItsFrontGives(t *testing.T) {
	tests := []struct {
		name   string
		header string
		values []string // the values of the header, each on a line of its own
		want   netip.Addr
	}{
		{"the front's", clientHeader, []string{"192.0.2.1"}, netip.MustParseAddr("192.0.2.1")},
		{"with spaces", clientHeader, []string{" 2001:db8::1 "}, netip.MustParseAddr("2001:db8::1")},
		{"an IPv4 address mapped to IPv6", clientHeader, []string{"::ffff:192.0.2.1"},
			netip.MustParseAddr("192.0.2.1")},
		{"none from the front", clientHeader, nil, netip.Addr{}},
		{"two lines", clientHeader, []string{"192.0.2.1", "192.0.2.2"}, netip.Addr{}},
		{"a list", clientHeader, []string{"192.0.2.1, 192.0.2.2"}, netip.Addr{}},
		{"not an address", clientHeader, []string{"unknown"}, netip.Addr{}},
		{"no front: the connection's", "", []string{"192.0.2.1"}, netip.MustParseAddr("198.51.100.200")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := httptest.NewRequestWithContext(t.Context(), http.MethodGet, route, nil)
			request.RemoteAddr = "198.51.100.200:50000"
			for _, value := range test.values {
				request.Header.Add(clientHeader, value)
			}
			if got := clientAddress(request, test.header); got != test.want {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

// The relay publishes the budget's limits a client reads in its information document, as package budget's
// Limitation gives them, beside its own.
func TestTheInformationDocumentPublishesTheBudgetsLimits(t *testing.T) {
	w := newWorldWith(t, budgetProfile(t, map[string]any{"subscriptionsPerConnection": 4, "filtersPerRequest": 2,
		"valuesPerFilter": 3, "connectionsPerNetwork": 1}))
	want := `"limitation":{"default_limit":3,"max_filter_values":3,"max_filters":2,"max_limit":3,` +
		`"max_message_length":4096,"max_subscriptions":4,"restricted_writes":true}`
	if got := w.store.generation().profile.information; !strings.Contains(string(got), want) {
		t.Errorf("the document is\n%s\nwant it to hold\n%s", got, want)
	}
}
