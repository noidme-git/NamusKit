package monitor_test

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/ws"
)

func TestTheGatesCanaryLogsInOverItsChallenge(t *testing.T) {
	tests := []struct {
		name      string
		refuses   bool
		wantWords string
	}{
		{"a gate that takes the login", false, ""},
		{"a gate that refuses it", true, "the relay refused the login (restricted)"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			gate := monitortest.NewRelay()
			gate.Challenge, gate.RefusesLogins = "a challenge", test.refuses
			gate.Serve(t)
			login, err := monitor.Login("gate.login", relayOf(gate, newClock()))
			if err != nil {
				t.Fatal(err)
			}
			err = checked(login)
			if got := wordsOf(err); got != test.wantWords {
				t.Fatalf("got %q, want %q", got, test.wantWords)
			}
			if test.refuses {
				return
			}
			logins := gate.LoggedIn()
			if len(logins) != 1 || logins[0].PubKey != monitorKey().PublicKey() ||
				logins[0].CreatedAt != start().Unix() {
				t.Errorf("the gate took %+v, want one login of the monitor's key, dated now", logins)
			}
		})
	}
}

// wordsOf is an error's text, or none for no error.
func wordsOf(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

// listing is the tests' search canary's listing: in a reserved category, with a tag the relay's policy asks for.
func listing() monitor.Listing {
	return monitor.Listing{Kind: 30402, Category: "canary-reserved", Tags: [][]string{{"g", "u4pruy"}}}
}

func TestTheSearchCanaryFindsItsListingOnceTheSearchRelayHasIt(t *testing.T) {
	relay := monitortest.NewRelay()
	relay.Challenge = "a challenge"
	relay.Serve(t)
	search := monitortest.NewRelay().Serve(t)
	c := newClock()
	canary, err := monitor.Search("search.listing", relayOf(relay, c), relayOf(search, c), listing())
	if err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- checked(canary) }()

	// The search relay hasn't indexed the listing at the first search; the canary waits, then searches again.
	first := <-search.Filters
	c.awaitWait(monitor.SearchPoll)
	search.Keep(relay.Events()...)
	c.Advance(monitor.SearchPoll)
	if err := <-done; err != nil {
		t.Fatalf("the canary failed: %v", err)
	}

	kept := relay.Events()
	if len(kept) != 1 {
		t.Fatalf("the relay keeps %d events, want the listing alone", len(kept))
	}
	listed := kept[0]
	word := strings.TrimPrefix(firstOf(listed.TagValues("title")), "canary ")
	if listed.Kind != 30402 || !slices.Equal(listed.TagValues("d"), []string{"canary"}) ||
		!slices.Equal(listed.TagValues("t"), []string{"canary-reserved"}) ||
		!slices.Equal(listed.TagValues("g"), []string{"u4pruy"}) || len(listed.TagValues("expiration")) != 1 ||
		word == "" || strings.Trim(word, "abcdefghijklmnopqrstuvwxyz") != "" {
		t.Errorf("listed %+v: want kind 30402 at d canary, in the reserved category, with the policy's tag, a title "+
			"of canary and one word of letters, and an expiration", listed)
	}
	if first.Search == nil || *first.Search != word || !slices.Equal(first.Authors, []string{listed.PubKey}) ||
		!slices.Equal(first.Tags["t"], []string{"canary-reserved"}) {
		t.Errorf("searched %+v: want the title's word among the monitor's listings in the category", first)
	}
}

// firstOf is the first of values, or none.
func firstOf(values []string) string {
	if len(values) == 0 {
		return ""
	}
	return values[0]
}

func TestTheSearchCanaryFailsWhenTheRelayRefusesItsListing(t *testing.T) {
	relay := monitortest.NewRelay()
	relay.Refusals[30402] = "restricted: this category is closed [catalogue@t]"
	relay.Serve(t)
	search := monitortest.NewRelay().Serve(t)
	c := newClock()
	canary, err := monitor.Search("search.listing", relayOf(relay, c), relayOf(search, c), listing())
	if err != nil {
		t.Fatal(err)
	}
	if got := wordsOf(checked(canary)); got != "the relay refused the canary listing (restricted)" {
		t.Errorf("got %q", got)
	}
}

func TestTheSearchCanaryRefusesAListingItCantMake(t *testing.T) {
	r := monitor.Relay{URL: "wss://relay.example.org/", Dial: ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage}},
		Signer: monitorKey()}
	tests := []struct {
		name    string
		listing monitor.Listing
	}{
		{"a kind that isn't addressable", monitor.Listing{Kind: 1, Category: "canary-reserved"}},
		{"no category", monitor.Listing{Kind: 30402}},
		{"a tag with no name", monitor.Listing{Kind: 30402, Category: "canary-reserved", Tags: [][]string{{}}}},
		{"an address of its own", monitor.Listing{Kind: 30402, Category: "canary-reserved",
			Tags: [][]string{{"d", "another"}}}},
		{"a category of its own", monitor.Listing{Kind: 30402, Category: "canary-reserved",
			Tags: [][]string{{"g", "u4pruy"}, {"t", "another"}}}},
		{"a title of its own", monitor.Listing{Kind: 30402, Category: "canary-reserved", Tags: [][]string{{"title"}}}},
		{"an expiration of its own", monitor.Listing{Kind: 30402, Category: "canary-reserved",
			Tags: [][]string{{"expiration", "1798102800"}}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := monitor.Search("search.listing", r, r, test.listing); !errors.Is(err, monitor.ErrOptions) {
				t.Errorf("got %v, want ErrOptions", err)
			}
		})
	}
}

func TestTheBlobServersCanaryAsksForABlobWithAHead(t *testing.T) {
	const hash = "b1674191a88ec5cdd733e4240a81803105dc412d6c6708d53ab94fc248f4f553"
	tests := []struct {
		name      string
		status    int
		wantWords string
	}{
		{"a server that has the blob", http.StatusOK, ""},
		{"a server that doesn't", http.StatusNotFound, "the blob server answered 404"},
		{"a redirect, which the canary doesn't follow", http.StatusFound, "the blob server answered 302"},
		{"a server that fails", http.StatusBadGateway, "the blob server answered 502"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			asked := make(chan string, 1)
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				asked <- r.Method + " " + r.URL.Path
				w.Header().Set("Location", "/elsewhere")
				w.WriteHeader(test.status)
			}))
			t.Cleanup(server.Close)
			head, err := monitor.Head("blob.head", server.URL+"/"+hash, nil)
			if err != nil {
				t.Fatal(err)
			}
			if got := wordsOf(checked(head)); got != test.wantWords {
				t.Errorf("got %q, want %q", got, test.wantWords)
			}
			if got := <-asked; got != "HEAD /"+hash {
				t.Errorf("the server was asked %s, want HEAD for the blob", got)
			}
		})
	}
}

func TestCanariesOverHTTPRefuseWhatTheyCantRunWith(t *testing.T) {
	tests := []struct {
		name string
		make func() (monitor.Canary, error)
	}{
		{"a HEAD over cleartext to a name", func() (monitor.Canary, error) {
			return monitor.Head("blob.head", "http://blobs.example.org/x", nil)
		}},
		{"a HEAD at a URL with a fragment", func() (monitor.Canary, error) {
			return monitor.Head("blob.head", "https://blobs.example.org/x#y", nil)
		}},
		{"a HEAD with no name", func() (monitor.Canary, error) {
			return monitor.Head("", "https://blobs.example.org/x", nil)
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := test.make(); !errors.Is(err, monitor.ErrOptions) {
				t.Errorf("got %v, want ErrOptions", err)
			}
		})
	}
}
