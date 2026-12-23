package nostr_test

import (
	"bytes"
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The serialisations and IDs below were made outside this module, by JavaScript's JSON.stringify of
// [0,pubkey,created_at,kind,tags,content] and SHA-256 over its UTF-8, as Nostr's clients make them.
func TestSerializedEscapesAsNIP01Says(t *testing.T) {
	tests := []struct {
		name      string
		createdAt int64
		kind      nostr.Kind
		tags      [][]string
		content   string
		want      string // the serialisation
		wantID    string
	}{
		{"no escapes", 1700000000, 1, [][]string{}, "hello",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"hello\"]",
			"eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"},
		{"a line break", 1700000000, 1, [][]string{}, "a\nb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\nb\"]",
			"0f27280ced498aba59c821e359b49fde712dfe43d54c0ea76c28e04a0a3678ea"},
		{"a double quote", 1700000000, 1, [][]string{}, "a\"b",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\\"b\"]",
			"3c3cc424607555fb04445b6f98e8d55d77490a24d6ed0bad3d6d309d97476cd8"},
		{"a backslash", 1700000000, 1, [][]string{}, "a\\b",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\\\b\"]",
			"a26c7d83d4defddcd785ce7fb1a0fc3379e921c684bc8231f42858070a266d25"},
		{"a carriage return", 1700000000, 1, [][]string{}, "a\rb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\rb\"]",
			"8caa5adc0a79d4f3a8173490873228843d4d902e0c5544a7e4c83d59666646f6"},
		{"a tab", 1700000000, 1, [][]string{}, "a\tb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\tb\"]",
			"1363568f536f58dfd8df2982bf20f1c50810804f69eb8ad7ee7089646f3404ba"},
		{"a backspace", 1700000000, 1, [][]string{}, "a\bb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\bb\"]",
			"f064a5acc77bc856fef1f7fff1c081ad06cdcce236ced2c0a7d4e6f8163e050d"},
		{"a form feed", 1700000000, 1, [][]string{}, "a\fb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\fb\"]",
			"7fb14f79045e78d9a5173efc212312b471e394496aeab31ccd64bd4e1f8288a1"},
		{"another control character, which JSON can't hold as it is", 1700000000, 1, [][]string{}, "a\u0001b",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\\u0001b\"]",
			"e41de30b76a305c50edb3971b4a8c03817ada1241012b7760c880743216fdc5b"},
		{"NUL", 1700000000, 1, [][]string{}, "\u0000",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"\\u0000\"]",
			"2d71bfa9033917c575603f3f07546d218356539661ae13e38ae3eb4826d27ef5"},
		{"the last control character", 1700000000, 1, [][]string{}, "\u001f",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"\\u001f\"]",
			"9bfeb21433196abca60de706d22460c9a756a5ef254a9138395c9fba7eb5175e"},
		{"DEL, as it is", 1700000000, 1, [][]string{}, "a\u007fb",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\u007fb\"]",
			"4f4743ce3c2e3a88542e993fe3e3a350d5962bb1a43661cfa6d4c5cdc9c9f856"},
		{"a slash, as it is", 1700000000, 1, [][]string{}, "a/b",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a/b\"]",
			"b974ed4cf1373de91ae740f02498d436783c03a5fdc6357dec863a9cefab6faa"},
		{"HTML's characters, as they are", 1700000000, 1, [][]string{}, "<a href=\"x\">&amp;</a>",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"<a href=\\\"x\\\">&amp;</a>\"]",
			"e9fee9af90bfc5b5b5a6c52e4e63f0a7c2814ee2a5da9b59ae39c95075c6a1c8"},
		{"the line and paragraph separators, as they are", 1700000000, 1, [][]string{}, "a\u2028b\u2029c",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"a\u2028b\u2029c\"]",
			"073ee849ae6914a2e185c0778a779eb47cdcb09dac133052ccb368618693c96f"},
		{"accents, scripts and emoji, as UTF-8", 1700000000, 1, [][]string{}, "\u00e9 \u0928\u092e\u0938\u094d\u0924\u0947 \U0001f600",
			"[0,\"" + samplePubKey + "\",1700000000,1,[],\"\u00e9 \u0928\u092e\u0938\u094d\u0924\u0947 \U0001f600\"]",
			"c21b40e1198debe4a6c416e0386e2743bba88274014d888314c87bdd0af90863"},
		{"escapes in tags", 1700000000, 1, [][]string{{"t", "a\"b\\c\n"}, {"e"}}, "",
			"[0,\"" + samplePubKey + "\",1700000000,1,[[\"t\",\"a\\\"b\\\\c\\n\"],[\"e\"]],\"\"]",
			"5a3ce81e5709b62cf5bb332a378c36249fc0775b5e4823d011251d459535645a"},
		{"the first date, and the largest kind", 0, 65535, [][]string{}, "",
			"[0,\"" + samplePubKey + "\",0,65535,[],\"\"]",
			"a5d7fa8b4ad7aa721a626866f10e42caa4a84f82156638572e4b1f4447f7d971"},
		{"the largest date", 9007199254740991, 30402, [][]string{{"d", "x:y"}}, "",
			"[0,\"" + samplePubKey + "\",9007199254740991,30402,[[\"d\",\"x:y\"]],\"\"]",
			"a81965c4ee23638f11e6f96118062ebc04ea13fa55d74142f0c7bc2f7baff9a0"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := nostr.Event{
				PubKey: samplePubKey, CreatedAt: test.createdAt, Kind: test.kind, Tags: test.tags, Content: test.content,
			}
			if got := string(event.Serialized()); got != test.want {
				t.Errorf("Serialized:\n got %q\nwant %q", got, test.want)
			}
			if got := event.ComputeID(); got != test.wantID {
				t.Errorf("ComputeID: got %s, want %s", got, test.wantID)
			}
		})
	}
}

// An event's kit-made vector: every escape at once, with tags, as NamusKitNostr's tests give it.
func TestComputeIDMatchesTheKitsVector(t *testing.T) {
	event := nostr.Event{
		PubKey:    samplePubKey,
		CreatedAt: 1700000000,
		Kind:      1,
		Tags: [][]string{
			{"p", samplePubKey},
			{"e", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "wss://relay.example.com/"},
		},
		Content: "quote \" backslash \\ newline \n tab \t cr \r bs \b ff \f ctrl \u0001 slash / unicode \u00e9 \U0001f600",
	}
	if got := event.ComputeID(); got != "cdf1863e54ea76a31574ff6c55e3b157e2981d6249f567bb846a17988d403d4f" {
		t.Errorf("ComputeID: got %s", got)
	}
}

func TestSerializedWritesNoTagsAsAnEmptyList(t *testing.T) {
	event := nostr.Event{PubKey: samplePubKey, CreatedAt: 1700000000, Kind: 1, Content: "hello"}
	if got := event.ComputeID(); got != sampleID {
		t.Errorf("an event with nil tags: got %s, want %s", got, sampleID)
	}
}

// An event's JSON is NIP-01's object: its keys in NIP-01's order, with no space, its strings escaped as Serialized
// escapes them, and nil tags as an empty list, which ParseEvent reads; encoding/json's own form writes them as null.
func TestEventJSON(t *testing.T) {
	head := `{"id":"` + sampleID + `","pubkey":"` + samplePubKey + `","created_at":1700000000,"kind":1,`
	tail := `,"sig":"` + sampleSig + `"}`
	tests := []struct {
		name  string
		event nostr.Event
		want  string
	}{
		{"the sample", sampleEvent(), head + `"tags":[],"content":"hello"` + tail},
		{"nil tags", func() nostr.Event { e := sampleEvent(); e.Tags = nil; return e }(),
			head + `"tags":[],"content":"hello"` + tail},
		{"tags of every shape", func() nostr.Event {
			e := sampleEvent()
			e.Tags = [][]string{{"t"}, {"e", ""}, {"x", "a\"b", "c"}}
			return e
		}(), head + `"tags":[["t"],["e",""],["x","a\"b","c"]],"content":"hello"` + tail},
		{"characters encoding/json escapes and JSON.stringify doesn't", func() nostr.Event {
			e := sampleEvent()
			e.Content = "<a & b>\u2028\u2029\x00\x7f"
			return e
		}(), head + `"tags":[],"content":"<a & b>` + "\u2028\u2029" + `\u0000` + "\x7f" + `"` + tail},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var written bytes.Buffer
			encoder := json.NewEncoder(&written)
			encoder.SetEscapeHTML(false)
			if err := encoder.Encode(test.event); err != nil {
				t.Fatalf("Encode: %v", err)
			}
			if got := strings.TrimSuffix(written.String(), "\n"); got != test.want {
				t.Errorf("JSON:\n got %s\nwant %s", got, test.want)
			}
			read, err := nostr.ParseEvent([]byte(test.want))
			if err != nil {
				t.Fatalf("ParseEvent: %v", err)
			}
			want := test.event
			if want.Tags == nil {
				want.Tags = [][]string{}
			}
			if !reflect.DeepEqual(read, want) {
				t.Errorf("ParseEvent: got %+v, want %+v", read, want)
			}
		})
	}
	// json.Marshal escapes <, > and & on top, which reads back as the same text.
	written, err := json.Marshal(struct{ Event nostr.Event }{func() nostr.Event {
		e := sampleEvent()
		e.Tags = nil
		return e
	}()})
	if err != nil || !strings.Contains(string(written), `"tags":[]`) {
		t.Errorf("json.Marshal of an event inside a value: %s, %v; want its tags as []", written, err)
	}
}
