package monitor_test

import (
	"context"
	"errors"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// canaryBlob is the SHA-256 of the blob the tests' blob server keeps for its canary.
const canaryBlob = "b1674191a88ec5cdd733e4240a81803105dc412d6c6708d53ab94fc248f4f553"

// sampleInstance is a neutral instance that runs every module: the gate in front of the relay at relay.example.org,
// search and the push relay at paths of it, and the blob server at blobs.example.org.
func sampleInstance() instance.Instance {
	accepted, refused := 1, int(refusedKind)
	route := func(hostname, path string) *instance.Route { return &instance.Route{Hostname: hostname, Path: path} }
	apps := []instance.App{{Name: "sample", Profile: "profiles/sample.json"}}
	return instance.Instance{V: instance.Version, Name: "sample",
		Hostnames: []string{"relay.example.org", "blobs.example.org"},
		Modules: []instance.Module{
			{Module: instance.Relay, Port: 7777, NIP11: &instance.NIP11{Name: "Sample relay"}},
			{Module: instance.Gate, Profile: "profiles/gate.json", Port: 7778, Route: route("relay.example.org", "/")},
			{Module: instance.Policy, Profile: "profiles/policy.json"},
			{Module: instance.Search, Profile: "profiles/search.json", Port: 7779,
				Route: route("relay.example.org", "/search")},
			{Module: instance.Blob, Port: 7780, Route: route("blobs.example.org", "/"), Apps: apps},
			{Module: instance.Push, Port: 7781, Route: route("relay.example.org", "/push/v1"), Apps: apps},
			{Module: instance.Moderation, Profile: "profiles/moderation.json"},
		},
		Canaries: &instance.Canaries{Every: config.Duration(every), Accepted: &accepted, Refused: &refused,
			Listing: &instance.CanaryListing{Kind: 30402, Category: "canary-reserved",
				Tags: [][]string{{"g", "u4pruy"}}}},
	}
}

// sampleSetup is what sampleInstance's canaries need beside it, reaching its modules over dial and transport.
func sampleSetup(c monitor.Clock, dial ws.DialOptions, transport http.RoundTripper) monitor.Setup {
	dial.MaxMessage, dial.Clock = maxMessage, c
	return monitor.Setup{Signer: monitorKey(), Dial: dial, Transport: transport, Refusal: refusal(), Blob: canaryBlob,
		Push: map[string]monitor.PushApp{"sample": {Key: monitortest.PushKey().ServerKey(),
			Labels: monitortest.PushLabels()}}}
}

// sampleModules are sampleInstance's modules, served in the test's process over TLS as the instance's tunnel serves
// them: relay.example.org's requests go to search or the push relay by their paths, and the rest to the gate in front
// of the relay, which asks for logins; blobs.example.org's go to the blob server, which keeps canaryBlob. Beside them,
// messages.example.org serves a relay the instance doesn't run, which the operator reads private messages on, and
// which asks for logins too.
type sampleModules struct {
	relay, search, messages *monitortest.Relay
	push                    *monitortest.PushRelay
	heads                   chan string
	// originDown, once set, has relay.example.org answer every request with 502, as a tunnel whose origin is down.
	originDown atomic.Bool
}

// serveSample serves sampleInstance's modules until the test ends, and gives them with the setup that reaches them,
// whichever host a canary names.
func serveSample(t *testing.T, c monitor.Clock) (*sampleModules, monitor.Setup) {
	t.Helper()
	m := &sampleModules{relay: monitortest.NewRelay(), search: monitortest.NewRelay(), messages: monitortest.NewRelay(),
		push: &monitortest.PushRelay{Status: http.StatusOK, Answer: `{"result":"ok"}`}, heads: make(chan string, 4)}
	m.messages.Challenge, m.messages.URL = "a challenge", "wss://messages.example.org/"
	m.relay.Challenge = "a challenge"
	m.relay.Document = `{"name":"Sample relay"}`
	m.relay.Refusals[refusedKind] = refusal().String()
	m.relay.URL = "wss://relay.example.org/"
	m.search.URL = "wss://relay.example.org/search"
	m.search.Indexes = m.relay
	relay, search, push, messages := m.relay.Handler(t), m.search.Handler(t), m.push.Handler(), m.messages.Handler(t)
	reach, _ := monitortest.ServeTLS(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Host == "messages.example.org":
			messages.ServeHTTP(w, r)
		case r.Host == "relay.example.org" && m.originDown.Load():
			w.WriteHeader(http.StatusBadGateway)
		case r.Host == "blobs.example.org":
			m.heads <- r.Method + " " + r.URL.Path
			if r.URL.Path != "/"+canaryBlob {
				w.WriteHeader(http.StatusNotFound)
			}
		case r.URL.Path == "/search":
			search.ServeHTTP(w, r)
		case r.URL.Path == "/push/v1":
			push.ServeHTTP(w, r)
		default:
			relay.ServeHTTP(w, r)
		}
	}))
	transport := reach.Transport()
	t.Cleanup(transport.CloseIdleConnections)
	return m, sampleSetup(c, ws.DialOptions{TLS: reach.TLS, NetDial: reach.Dial}, transport)
}

// namesOf are the canaries' names, in order.
func namesOf(canaries []monitor.Canary) []string {
	names := make([]string, len(canaries))
	for index, canary := range canaries {
		names[index] = canary.Name
	}
	return names
}

func TestAnInstancesCanariesCheckEachModuleItRunsAtItsRoute(t *testing.T) {
	c := newClock()
	m, setup := serveSample(t, c)
	canaries, err := monitor.ForInstance(sampleInstance(), setup)
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"relay.nip11", "relay.accepted", "relay.refused", "gate.login", "search.listing", "blob.head",
		"push.hello.sample"}
	if got := namesOf(canaries); !slices.Equal(got, want) {
		t.Fatalf("got canaries %q, want %q", got, want)
	}
	for _, canary := range canaries {
		if err := checked(canary); err != nil {
			t.Errorf("%s failed: %v", canary.Name, err)
		}
	}

	var kinds []nostr.Kind
	for _, event := range m.relay.Events() {
		kinds = append(kinds, event.Kind)
	}
	if !slices.Equal(kinds, []nostr.Kind{1, 30402}) {
		t.Errorf("the relay keeps events of kinds %v, want the accepted kind's canary, then the canary listing", kinds)
	}
	for _, login := range m.relay.LoggedIn() {
		if !slices.Equal(login.TagValues("relay"), []string{"wss://relay.example.org/"}) {
			t.Errorf("a login names %q, want the gate's URL", login.TagValues("relay"))
		}
	}
	select {
	case head := <-m.heads:
		if head != "HEAD /"+canaryBlob {
			t.Errorf("the blob server was asked %s, want a HEAD for the canary's blob", head)
		}
	default:
		t.Error("the blob server was asked nothing")
	}
	select {
	case op := <-m.push.Ops:
		if op != "hello" {
			t.Errorf("the push relay was sent %q, want hello", op)
		}
	default:
		t.Error("the push relay was sent nothing")
	}
}

// recorder is a transport and a dialer that record where the canaries go, and connect nowhere.
type recorder struct {
	lock  sync.Mutex
	asked []string
}

// RoundTrip records the request's method and URL, and fails it.
func (r *recorder) RoundTrip(request *http.Request) (*http.Response, error) {
	r.record(request.Method + " " + request.URL.String())
	return nil, errors.New("no network in this test")
}

// dial records the address, and fails.
func (r *recorder) dial(_ context.Context, _, address string) (net.Conn, error) {
	r.record("dial " + address)
	return nil, errors.New("no network in this test")
}

// record records one place a canary went.
func (r *recorder) record(place string) {
	r.lock.Lock()
	defer r.lock.Unlock()
	r.asked = append(r.asked, place)
}

// places are the places recorded, in order.
func (r *recorder) places() []string {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.asked)
}

// A module nothing outside its host reaches has no canary: the monitor reaches modules as people do. A relay with a
// route of its own is reached there, not at the gate.
func TestAModuleWithNoRouteHasNoCanary(t *testing.T) {
	inst := sampleInstance()
	for index := range inst.Modules {
		module := &inst.Modules[index]
		switch module.Module {
		case instance.Search, instance.Push:
			module.Route = nil
		case instance.Relay:
			module.Route = &instance.Route{Hostname: "relay.example.org", Path: "/relay"}
		}
	}
	inst.Canaries.Listing = nil
	var places recorder
	canaries, err := monitor.ForInstance(inst, sampleSetup(newClock(), ws.DialOptions{NetDial: places.dial}, &places))
	if err != nil {
		t.Fatal(err)
	}
	if got, want := namesOf(canaries), []string{"relay.nip11", "relay.accepted", "relay.refused", "gate.login",
		"blob.head"}; !slices.Equal(got, want) {
		t.Fatalf("got canaries %q, want %q", got, want)
	}
	for _, canary := range canaries {
		_ = checked(canary)
	}
	want := []string{"GET https://relay.example.org/relay", "dial relay.example.org:443", "dial relay.example.org:443",
		"dial relay.example.org:443", "HEAD https://blobs.example.org/" + canaryBlob}
	if got := places.places(); !slices.Equal(got, want) {
		t.Errorf("the canaries went to %q, want %q", got, want)
	}
}

func TestForInstanceRefusesCanariesItCantMake(t *testing.T) {
	removing := func(kind instance.ModuleKind) func(*instance.Instance, *monitor.Setup) {
		return func(inst *instance.Instance, _ *monitor.Setup) {
			inst.Modules = slices.DeleteFunc(inst.Modules, func(m instance.Module) bool { return m.Module == kind })
		}
	}
	tests := []struct {
		name      string
		edit      func(*instance.Instance, *monitor.Setup)
		wantWords string
	}{
		{"an instance nothing monitors", func(inst *instance.Instance, _ *monitor.Setup) { inst.Canaries = nil },
			"the instance names no canaries"},
		{"a setup with no key", func(_ *instance.Instance, setup *monitor.Setup) { setup.Signer = nil },
			"the setup gives no signer or no message limit"},
		{"a setup with no message limit", func(_ *instance.Instance, setup *monitor.Setup) { setup.Dial.MaxMessage = 0 },
			"the setup gives no signer or no message limit"},
		{"a refused kind with no refusal to expect",
			func(_ *instance.Instance, setup *monitor.Setup) { setup.Refusal = nostr.Reason{} },
			"the instance's canaries name a refused kind, and the setup gives no refusal to expect"},
		{"a relay's kinds and no route to the relay", removing(instance.Gate),
			"the instance's canaries name kinds for a relay no route reaches"},
		{"search with no canary listing",
			func(inst *instance.Instance, _ *monitor.Setup) { inst.Canaries.Listing = nil },
			"search runs, and the instance's canaries name no listing for it"},
		{"a canary listing that names a tag the canary sets itself", func(inst *instance.Instance, _ *monitor.Setup) {
			inst.Canaries.Listing.Tags = append(inst.Canaries.Listing.Tags, []string{"title", "another"})
		}, "the instance's canary listing names a tag the canary sets itself: d, t, title or expiration"},
		{"a blob server with no blob to ask for", func(_ *instance.Instance, setup *monitor.Setup) { setup.Blob = "" },
			"the blob server runs, and the setup names no blob, by its SHA-256, for it to ask for"},
		{"a blob that isn't named by its SHA-256",
			func(_ *instance.Instance, setup *monitor.Setup) { setup.Blob = strings.ToUpper(canaryBlob) },
			"the blob server runs, and the setup names no blob, by its SHA-256, for it to ask for"},
		{"a push app with no key and labels", func(_ *instance.Instance, setup *monitor.Setup) { setup.Push = nil },
			"the push relay serves an app the setup gives no key and labels for"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			inst, setup := sampleInstance(), sampleSetup(newClock(), ws.DialOptions{}, nil)
			test.edit(&inst, &setup)
			_, err := monitor.ForInstance(inst, setup)
			if !errors.Is(err, monitor.ErrOptions) || !strings.HasSuffix(wordsOf(err), ": "+test.wantWords) {
				t.Errorf("got %v, want ErrOptions: %s", err, test.wantWords)
			}
		})
	}
}

// Search lists its canary on the relay, so an instance whose canaries name no kinds for the relay, and that no route
// reaches the relay of, has no relay canaries, and its search no relay to list on.
func TestSearchWithNoRelayToListOnIsRefused(t *testing.T) {
	inst := sampleInstance()
	inst.Canaries.Accepted, inst.Canaries.Refused = nil, nil
	inst.Modules = slices.DeleteFunc(inst.Modules, func(m instance.Module) bool { return m.Module == instance.Gate })
	_, err := monitor.ForInstance(inst, sampleSetup(newClock(), ws.DialOptions{}, nil))
	if want := "search runs, and no route reaches the relay to list its canary on"; !errors.Is(err, monitor.ErrOptions) ||
		!strings.HasSuffix(wordsOf(err), ": "+want) {
		t.Errorf("got %v, want ErrOptions: %s", err, want)
	}
}
