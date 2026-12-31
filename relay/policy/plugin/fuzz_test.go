package plugin_test

import (
	"bytes"
	"reflect"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzRequestLine gives the codec any line, as a relay writes one, and holds it to the protocol: ParseRequest's
// refusal keeps strict's bounds (testkit.CheckRefusal); a request it reads has the event its raw JSON gives, a
// receipt at a whole second in UTC within the dates an event may give, a client's address exactly when its source is
// a client's, of that source's family and with no zone, and an authed that is empty or a key; EventID gives an ID
// or nothing for any line, and the event's ID for a request ParseRequest reads; and Reply answers the line, with the
// ID EventID gives and any verdict, a reason the line's own text among them, in exactly one line (checkReply). Its
// seeds hold every line a unit table gives.
func FuzzRequestLine(f *testing.F) {
	// Beside the unit tables' lines: a request with every value at its bound, and one from an IPv4 address mapped
	// into IPv6, which is a client over IPv6.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"type":"new","event":{"id":"`+eventID+`","pubkey":"`+eventID+`","created_at":9007199254740991,`+
			`"kind":65535,"tags":[],"content":"\u2028\n","sig":"`+eventID+eventID+`"},"receivedAt":9007199254740991,`+
			`"sourceType":"Sync","sourceInfo":"\u0000","authed":null}`),
		[]byte(`{"type":"new","event":{"id":"`+eventID+`","pubkey":"`+eventID+`","created_at":0,"kind":0,`+
			`"tags":[[""]],"content":"","sig":"`+eventID+eventID+`"},"receivedAt":0,"sourceType":"IP6",`+
			`"sourceInfo":"::ffff:192.0.2.9","authed":"`+eventID+`"}`+"\n"),
	)
	f.Fuzz(func(t *testing.T, line []byte) {
		request, err := plugin.ParseRequest(line)
		testkit.CheckRefusal(t, err)
		id := plugin.EventID(line)
		if id != "" && !nostr.IsEventID(id) {
			t.Errorf("EventID named %q, which isn't an event's ID", id)
		}
		if err == nil {
			checkRequest(t, request)
			if id != request.Event.ID {
				t.Errorf("EventID named %q for a request about %q", id, request.Event.ID)
			}
		}
		words := nostr.Reason{Code: nostr.CodeBlocked, Words: string(line), Rule: "fuzz.line"}
		for _, verdict := range []policy.Verdict{
			{Action: policy.Accept},
			{Action: policy.ShadowReject, Reason: words},
			{Action: policy.Reject, Reason: words},
			{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: "held", Rule: "hold.x"}},
			{Action: policy.Reject},
			{Action: "unknown", Reason: words},
		} {
			checkReply(t, id, verdict, plugin.Reply(id, verdict))
		}
	})
}

// eventID is 64 lowercase hex digits: an event's ID, a key, and half a signature, in the fuzz test's seeds. It isn't
// the hex key testkit.PlantKeys plants, which no refusal may repeat, as a key in a path would.
const eventID = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

// checkRequest checks a request ParseRequest read against the protocol.
func checkRequest(t *testing.T, request plugin.Request) {
	t.Helper()
	if event, err := nostr.ParseEvent(request.Raw); err != nil || !reflect.DeepEqual(event, request.Event) {
		t.Errorf("read the event %+v from %s, which reads as %+v, %v", request.Event, request.Raw, event, err)
	}
	received := request.Received
	if received.Location() != time.UTC || received.Nanosecond() != 0 || received.Unix() < 0 ||
		received.Unix() > 1<<53-1 {
		t.Errorf("read a receipt at %v", received)
	}
	isClient := request.Source == policy.SourceIPv4 || request.Source == policy.SourceIPv6
	address := request.Address
	if address.IsValid() != isClient || address.Zone() != "" ||
		isClient && address.Is4() != (request.Source == policy.SourceIPv4) {
		t.Errorf("read a request from %q with the address %v", request.Source, address)
	}
	if request.Authed != "" && !nostr.IsEventID(request.Authed) {
		t.Errorf("read the authed %q", request.Authed)
	}
}

// checkReply checks reply, Reply's answer for the event id names with verdict: exactly one line, ended by its
// newline, holding one JSON object that strict reads with its keys in the protocol's order, id first; its id is
// id; its action is the protocol's for the verdict, reject for one it doesn't know; and its msg is the reason's
// text for a refusal or a hold that gives one, and left out otherwise. A reason's text that isn't UTF-8 is written
// with JSON's replacement for each byte, so its msg is checked only when it is.
func checkReply(t *testing.T, id string, verdict policy.Verdict, reply []byte) {
	t.Helper()
	var got struct {
		ID     string  `json:"id"`
		Action string  `json:"action"`
		Msg    *string `json:"msg"`
	}
	if bytes.IndexByte(reply, '\n') != len(reply)-1 || !bytes.HasPrefix(reply, []byte(`{"id":`)) ||
		strict.Decode(reply, &got) != nil || got.ID != id {
		t.Fatalf("answered %v about %q with %q", verdict, id, reply)
	}
	action, msg := "reject", verdict.Reason.String()
	switch verdict.Action {
	case policy.Accept:
		action, msg = "accept", ""
	case policy.ShadowReject:
		action, msg = "shadowReject", ""
	}
	if verdict.Reason == (nostr.Reason{}) {
		msg = ""
	}
	switch {
	case got.Action != action:
		t.Errorf("answered %v with the action %q", verdict, got.Action)
	case msg == "" && got.Msg != nil:
		t.Errorf("answered %v with a msg", verdict)
	case msg != "" && (got.Msg == nil || utf8.ValidString(msg) && *got.Msg != msg):
		t.Errorf("answered %v with the msg %v", verdict, got.Msg)
	}
}
