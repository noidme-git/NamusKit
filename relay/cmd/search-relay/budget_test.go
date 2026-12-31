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

// dialFrom opens a connection to the relay at host, its address and port, through a front, as a gate or a tunnel
// brings each client to the relay on the host, which gives the relay address as the client's in the relay's client
// header. The client ends it when the test ends.
func dialFrom(t *testing.T, host, address string) *ws.Conn {
	t.Helper()
	front := httptest.NewServer(&httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(&url.URL{Scheme: "http", Host: host})
		r.Out.Header.Set(clientHeader, address)
	}})
	t.Cleanup(front.Close)
	conn, err := ws.Dial(t.Context(), "ws://"+front.Listener.Addr().String()+route,
		ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close(ws.NormalClosure, "", time.Now().Add(ws.DefaultCloseWait)) })
	return conn
}

// dialFrom opens a connection to the live relay through a front that gives address as the client's, as dialFrom does.
func (l *live) dialFrom(address string) *ws.Conn {
	l.t.Helper()
	relay, err := url.Parse(l.url)
	if err != nil {
		l.t.Fatal(err)
	}
	return dialFrom(l.t, relay.Host, address)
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
	l := serveWorld(t, w, w.clock)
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
	l := serveWorld(t, w, w.clock)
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

// TestWhatANetworkSpentOutlivesAProfileThatKeepsItsBudget: a profile loaded again that gives the same budget keeps
// what each network has spent, so a network that has spent its reads still waits; one that changes the budget starts
// it again, for the connections opened from then on.
func TestWhatANetworkSpentOutlivesAProfileThatKeepsItsBudget(t *testing.T) {
	paced := map[string]any{"readsPerNetwork": map[string]any{"count": 1, "per": "20s"}}
	w := newSwapped(t)
	w.swap(budgetProfile(t, paced))
	l := serveWorld(t, w.world, w.clock)
	count := exchange{message: `["COUNT","c",{"search":"drill"}]`, replies: []string{`["COUNT","c",{"count":3}]`}}
	askAll(t, l.dialFrom("192.0.2.1"), []exchange{count})
	same := budgetProfile(t, paced)
	same["query"] = map[string]any{"words": 5} // another profile, whose budget is the same
	w.swap(same)
	askAll(t, l.dialFrom("192.0.2.1"), []exchange{{message: count.message, replies: []string{
		`["CLOSED","c","rate-limited: reading too fast from this network [budget.reads retry=20]"]`}}})
	w.swap(budgetProfile(t, map[string]any{"readsPerNetwork": map[string]any{"count": 2, "per": "20s"}}))
	askAll(t, l.dialFrom("192.0.2.1"), []exchange{count})
}

// A client's address is the one its front gives, never the connection's own, which is the host's: a request whose
// header gives none, or more than one, counts as the zero Addr, which the budget counts as a network of its own.
func TestAClientsAddressIsTheOneItsFrontGives(t *testing.T) {
	tests := []struct {
		name   string
		values []string // the values of the header, each on a line of its own
		want   netip.Addr
	}{
		{"the front's", []string{"192.0.2.1"}, netip.MustParseAddr("192.0.2.1")},
		{"with spaces", []string{" 2001:db8::1 "}, netip.MustParseAddr("2001:db8::1")},
		{"an IPv4 address mapped to IPv6", []string{"::ffff:192.0.2.1"}, netip.MustParseAddr("192.0.2.1")},
		{"none from the front", nil, netip.Addr{}},
		{"two lines", []string{"192.0.2.1", "192.0.2.2"}, netip.Addr{}},
		{"a list", []string{"192.0.2.1, 192.0.2.2"}, netip.Addr{}},
		{"not an address", []string{"unknown"}, netip.Addr{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := httptest.NewRequestWithContext(t.Context(), http.MethodGet, route, nil)
			request.RemoteAddr = "198.51.100.200:50000" // the connection's own
			for _, value := range test.values {
				request.Header.Add(clientHeader, value)
			}
			if got := clientAddress(request, clientHeader); got != test.want {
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
