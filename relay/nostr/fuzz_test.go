package nostr_test

import (
	"bytes"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParseEvent reads any document as an event and holds ParseEvent to what it promises: a refusal within strict's
// bounds (testkit.CheckRefusal); and an event it takes, which MarshalJSON writes as JSON that ParseEvent reads back as
// the same event and that writes again as the same bytes, and whose Serialized form encoding/json reads as the array
// NIP-01 hashes: 0, then its pubkey, created_at, kind, tags and content. Its seeds hold every event a unit table
// refuses.
func FuzzParseEvent(f *testing.F) {
	// Beside the unit tables' events: an event at every bound ParseEvent takes, and one whose content and tags hold
	// every character Serialized escapes and some it doesn't.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"id":"`+sampleID+`","pubkey":"`+samplePubKey+`","created_at":9007199254740991,"kind":65535,`+
			`"tags":[],"content":"","sig":"`+sampleSig+`"}`),
		[]byte(`{"id":"`+sampleID+`","pubkey":"`+samplePubKey+`","created_at":0,"kind":0,"tags":[["",""],["e"]],`+
			`"content":"\u0000\u001f\b\f\n\r\t\"\\/<>&\u2028\u2029\u007f\ud83d\ude00\ufffd","sig":"`+sampleSig+`"}`),
	)
	f.Fuzz(func(t *testing.T, raw []byte) {
		event, err := nostr.ParseEvent(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			return
		}
		written, err := event.MarshalJSON()
		if err != nil {
			t.Fatalf("MarshalJSON: %v", err)
		}
		again, err := nostr.ParseEvent(written)
		if err != nil || !reflect.DeepEqual(again, event) {
			t.Fatalf("read %+v; its JSON %s reads back as %+v, %v", event, written, again, err)
		}
		if rewritten, _ := again.MarshalJSON(); !bytes.Equal(rewritten, written) {
			t.Errorf("written as %s, then as %s", written, rewritten)
		}
		checkSerialized(t, event)
	})
}

// checkSerialized checks that encoding/json reads the event's Serialized form as NIP-01's array of the fields its ID
// hashes, each as the event gives it.
func checkSerialized(t *testing.T, event nostr.Event) {
	t.Helper()
	var hashed struct {
		zero      int
		pubKey    string
		createdAt int64
		kind      nostr.Kind
		tags      [][]string
		content   string
	}
	var values []json.RawMessage
	err := json.Unmarshal(event.Serialized(), &values)
	if err == nil && len(values) == 6 {
		err = errors.Join(json.Unmarshal(values[0], &hashed.zero), json.Unmarshal(values[1], &hashed.pubKey),
			json.Unmarshal(values[2], &hashed.createdAt), json.Unmarshal(values[3], &hashed.kind),
			json.Unmarshal(values[4], &hashed.tags), json.Unmarshal(values[5], &hashed.content))
	}
	tags := event.Tags
	if len(tags) == 0 {
		tags = [][]string{}
	}
	if err != nil || len(values) != 6 || hashed.zero != 0 || hashed.pubKey != event.PubKey ||
		hashed.createdAt != event.CreatedAt || hashed.kind != event.Kind || !reflect.DeepEqual(hashed.tags, tags) ||
		hashed.content != event.Content {
		t.Errorf("Serialized wrote %s, which encoding/json reads as %+v (%v)", event.Serialized(), hashed, err)
	}
}

// FuzzParseRumor reads any document as a rumor and holds ParseRumor to what it promises: a refusal within strict's
// bounds, or WrongID; and a rumor it takes, with the ID its fields give and no Sig, which MarshalRumor writes as JSON
// that ParseRumor reads back as the same rumor and that writes again as the same bytes. Its seeds hold every rumor a
// unit table refuses.
func FuzzParseRumor(f *testing.F) {
	// Beside the unit tables' rumors, one with no id and no sig at the bounds ParseRumor takes.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"pubkey":"`+samplePubKey+`","created_at":9007199254740991,"kind":65535,"tags":[["a","\u2028"]],`+
			`"content":"\u0000<&>"}`),
	)
	f.Fuzz(func(t *testing.T, raw []byte) {
		rumor, err := nostr.ParseRumor(raw)
		if err != nostr.WrongID {
			testkit.CheckRefusal(t, err)
		}
		if err != nil {
			return
		}
		if rumor.ID != rumor.ComputeID() || rumor.Sig != "" {
			t.Errorf("read a rumor with the ID %q, its fields giving %q, and the Sig %q", rumor.ID, rumor.ComputeID(),
				rumor.Sig)
		}
		written := rumor.MarshalRumor()
		again, err := nostr.ParseRumor(written)
		if err != nil || !reflect.DeepEqual(again, rumor) {
			t.Fatalf("read %+v; written as %s, it reads back as %+v, %v", rumor, written, again, err)
		}
		if rewritten := again.MarshalRumor(); !bytes.Equal(rewritten, written) {
			t.Errorf("written as %s, then as %s", written, rewritten)
		}
	})
}

// FuzzParseFilter reads any document as a filter and holds ParseFilter to what it promises: a refusal within
// strict's bounds; and a filter it takes, which MarshalJSON writes, without refusing it, as one JSON object with no
// key twice that ParseFilter reads back as the same filter and that writes again as the same bytes. Its seeds hold
// every filter a unit table refuses.
func FuzzParseFilter(f *testing.F) {
	// Beside the unit tables' filters: one with every key at the bounds ParseFilter takes, empty lists among them, and
	// one whose keys are all null, which it reads as left out.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"ids":[],"authors":["`+samplePubKey+`"],"kinds":[0,65535],"#e":[],"#p":["`+samplePubKey+`"],`+
			`"#Z":["","\u0000"],"#a":["30023:`+samplePubKey+`:"],"since":0,"until":9007199254740991,`+
			`"limit":9007199254740991,"search":"\u2028<&>"}`),
		[]byte(`{"ids":null,"authors":null,"kinds":null,"#e":null,"since":null,"until":null,"limit":null,`+
			`"search":null}`),
	)
	f.Fuzz(func(t *testing.T, raw []byte) {
		filter, err := nostr.ParseFilter(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			return
		}
		written, err := filter.MarshalJSON()
		if err != nil {
			t.Fatalf("MarshalJSON refused a filter ParseFilter read: %v", err)
		}
		if read := testkit.ReadJSON(written); !read.IsOneValue || read.HasDuplicateKey || read.Depth > 2 {
			t.Errorf("written as %s, which encoding/json reads as %+v", written, read)
		}
		again, err := nostr.ParseFilter(written)
		if err != nil || !reflect.DeepEqual(again, filter) {
			t.Fatalf("read %+v; its JSON %s reads back as %+v, %v", filter, written, again, err)
		}
		if rewritten, _ := again.MarshalJSON(); !bytes.Equal(rewritten, written) {
			t.Errorf("written as %s, then as %s", written, rewritten)
		}
	})
}

// FuzzParseAddress reads any text as an address and holds ParseAddress to what it promises: NotAnAddress or
// NotAddressable, or an address of a replaceable kind with no d or of an addressable kind, whose String is the text
// it read. Its seeds hold every text a unit table refuses.
func FuzzParseAddress(f *testing.F) {
	// Beside the unit tables' texts, the largest kind with a d that holds a colon, a NUL and bytes that aren't UTF-8.
	testkit.CheckSeeds(f, f.Name(), []byte("39999:"+samplePubKey+":\x00:\xff"))
	f.Fuzz(func(t *testing.T, text []byte) {
		address, err := nostr.ParseAddress(string(text))
		switch {
		case err == nostr.NotAnAddress || err == nostr.NotAddressable:
			if address != (nostr.Address{}) {
				t.Errorf("refused %q, giving %+v", text, address)
			}
		case err != nil:
			t.Errorf("refused %q with %v", text, err)
		case address.String() != string(text):
			t.Errorf("read %q as %+v, whose text is %q", text, address, address.String())
		case address.Kind.Class() != nostr.Addressable && (address.Kind.Class() != nostr.Replaceable ||
			address.Identifier != ""):
			t.Errorf("read %q as an address no event has", text)
		}
	})
}

// FuzzParseReason reads any text as a reason and holds ParseReason to what it promises: NotAReason, or a reason
// whose String is the text it read and that Validate takes, with words that are one line. Its seeds hold every text
// a unit table refuses, and the text of every reason Validate refuses.
func FuzzParseReason(f *testing.F) {
	// Beside the unit tables' texts: a reason with every part at its bound, and brackets that just miss a rule's.
	testkit.CheckSeeds(f, f.Name(),
		[]byte("rate-limited: x [a.-9@_z-0 retry=2147483647]"),
		[]byte("blocked: x [a retry=2147483648]"),
		[]byte("blocked: x [a retry=01]"),
		[]byte("auth-required: x [a@]"),
		[]byte("invalid: [a] [b]"),
		[]byte("error: \u00a0\u200b [a]"),
	)
	f.Fuzz(func(t *testing.T, text []byte) {
		reason, err := nostr.ParseReason(string(text))
		switch {
		case err == nostr.NotAReason:
			if reason != (nostr.Reason{}) {
				t.Errorf("refused %q, giving %+v", text, reason)
			}
		case err != nil:
			t.Errorf("refused %q with %v", text, err)
		case reason.String() != string(text):
			t.Errorf("read %q as %+v, whose text is %q", text, reason, reason.String())
		case reason.Validate() != nil:
			t.Errorf("read %q as %+v, which Validate refuses", text, reason)
		case reason.Words == "" || strings.ContainsAny(reason.Words, "\r\n\u2028\u2029"):
			t.Errorf("read %q with words that aren't one line: %q", text, reason.Words)
		}
	})
}

// FuzzParseRelayMessage reads any document as a message a relay sends and holds ParseRelayMessage to what it
// promises: a refusal within strict's bounds; and a message it takes, which encoding/json writes back, as the values
// of its label, as a message ParseRelayMessage reads as the same one. Its seeds hold every message a unit table
// refuses.
func FuzzParseRelayMessage(f *testing.F) {
	// Beside the unit tables' messages: a subscription of 64 bytes, and an OK at its bounds.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`["EOSE","`+strings.Repeat("s", 64)+`"]`),
		[]byte(`["OK","`+sampleID+`",false,""]`),
	)
	f.Fuzz(func(t *testing.T, raw []byte) {
		message, err := nostr.ParseRelayMessage(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			return
		}
		written, err := json.Marshal(relayMessageValues(message))
		if err != nil {
			t.Fatalf("writing %+v: %v", message, err)
		}
		if again, err := nostr.ParseRelayMessage(written); err != nil || !reflect.DeepEqual(again, message) {
			t.Errorf("read %+v; written as %s, it reads back as %+v, %v", message, written, again, err)
		}
	})
}

// relayMessageValues are a message's values, as its label gives them: its label alone for a label
// ParseRelayMessage doesn't read past.
func relayMessageValues(message nostr.RelayMessage) []any {
	switch message.Type {
	case nostr.MessageEvent:
		return []any{message.Type, message.Subscription, message.Event}
	case nostr.MessageEndOfStored:
		return []any{message.Type, message.Subscription}
	case nostr.MessageClosed:
		return []any{message.Type, message.Subscription, message.Text}
	case nostr.MessageNotice:
		return []any{message.Type, message.Text}
	case nostr.MessageOK:
		return []any{message.Type, message.EventID, message.Accepted, message.Text}
	case nostr.MessageChallenge:
		return []any{message.Type, message.Challenge}
	}
	return []any{message.Type}
}

// FuzzParseClientMessage reads any document as a message a client sends and holds ParseClientMessage to what it
// promises: it takes exactly the messages its doc says it does (isClientMessage); a refusal within strict's bounds,
// with no filter and no event, and a subscription only when it's the document's own second value, of a label that has
// one (checkNamed); and a message it takes, which encoding/json writes back, as the values of its label, as a message
// ParseClientMessage reads as the same one. Its seeds hold every message a unit table reads or refuses.
func FuzzParseClientMessage(f *testing.F) {
	// Beside the unit tables' messages: a subscription of 64 bytes, and one of 64 bytes that JSON writes as more.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`["CLOSE","`+strings.Repeat("s", 64)+`"]`),
		[]byte(`["REQ","`+strings.Repeat(`\u0001`, 64)+`",{}]`),
	)
	f.Fuzz(func(t *testing.T, raw []byte) {
		message, err := nostr.ParseClientMessage(raw)
		testkit.CheckRefusal(t, err)
		if takes := isClientMessage(raw); takes != (err == nil) {
			t.Fatalf("read %.200q as %+v, %v; its doc takes it: %v", raw, message, err, takes)
		}
		if err != nil {
			if message.Filters != nil || !reflect.DeepEqual(message.Event, nostr.Event{}) {
				t.Errorf("refused with %v, giving %+v", err, message)
			}
			checkNamed(t, raw, message)
			return
		}
		written, err := json.Marshal(clientMessageValues(message))
		if err != nil {
			t.Fatalf("writing %+v: %v", message, err)
		}
		if again, err := nostr.ParseClientMessage(written); err != nil || !reflect.DeepEqual(again, message) {
			t.Errorf("read %+v; written as %s, it reads back as %+v, %v", message, written, again, err)
		}
	})
}

// isClientMessage reports whether raw is a message as ParseClientMessage's doc says one is, by the readers its parts
// have, each fuzzed alone: an array strict takes, of a label's text and then its values, a subscription of 1 to 64
// bytes and one or more filters ParseFilter takes for a REQ or a COUNT, a subscription alone for a CLOSE, an event
// ParseEvent takes for an EVENT, and any for another label.
func isClientMessage(raw []byte) bool {
	var values []json.RawMessage
	if strict.Decode(raw, &values) != nil || len(values) == 0 || values[0][0] != '"' {
		return false
	}
	var label string
	_ = json.Unmarshal(values[0], &label)
	isNamed := func() bool {
		var subscription string
		return len(values) > 1 && values[1][0] == '"' && json.Unmarshal(values[1], &subscription) == nil &&
			len(subscription) > 0 && len(subscription) <= 64
	}
	switch nostr.MessageType(label) {
	case nostr.MessageRequest, nostr.MessageCount:
		return isNamed() && len(values) > 2 && !slices.ContainsFunc(values[2:], func(filter json.RawMessage) bool {
			_, err := nostr.ParseFilter(filter)
			return err != nil
		})
	case nostr.MessageClose:
		return isNamed() && len(values) == 2
	case nostr.MessageEvent:
		if len(values) != 2 {
			return false
		}
		_, err := nostr.ParseEvent(values[1])
		return err == nil
	}
	return true
}

// checkNamed checks what a refused message still names, by encoding/json's reading of raw: its label is the first
// value's text, or none; and its subscription is the second's, from 1 to 64 bytes, of a REQ, a COUNT or a CLOSE, or
// none. A relay answers the subscription it names with a CLOSED, so it never names another.
func checkNamed(t *testing.T, raw []byte, message nostr.ClientMessage) {
	t.Helper()
	var values []any
	_ = json.Unmarshal(raw, &values) // no values of what isn't one JSON array
	text := func(at int) string {
		if at >= len(values) {
			return ""
		}
		value, _ := values[at].(string)
		return value
	}
	hasOne := message.Type == nostr.MessageRequest || message.Type == nostr.MessageCount ||
		message.Type == nostr.MessageClose
	switch {
	case message.Type != "" && string(message.Type) != text(0):
		t.Errorf("read the label %q of %.200q", message.Type, raw)
	case message.Subscription != "" && (!hasOne || message.Subscription != text(1) || len(message.Subscription) > 64):
		t.Errorf("read the subscription %q of %.200q", message.Subscription, raw)
	}
}

// clientMessageValues are a message's values, as its label gives them: its label alone for a label
// ParseClientMessage doesn't read past.
func clientMessageValues(message nostr.ClientMessage) []any {
	switch message.Type {
	case nostr.MessageRequest, nostr.MessageCount:
		values := []any{message.Type, message.Subscription}
		for _, filter := range message.Filters {
			values = append(values, filter)
		}
		return values
	case nostr.MessageClose:
		return []any{message.Type, message.Subscription}
	case nostr.MessageEvent:
		return []any{message.Type, message.Event}
	}
	return []any{message.Type}
}
