package shape_test

import (
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// recipient is a public key a gift wrap names its recipient by: 64 lowercase hex digits.
var recipient = strings.Repeat("0f", 32)

// mailbox is a tags rule with a private mailbox's shapes. A gift wrap, kind 1059, names its recipient in one p tag,
// and may carry other tags; one that lives seconds, kind 21059, names its recipient in one p tag, may give one
// expiration, and carries no other tag.
const mailbox = `{"rule": "tags", "options": {"shapes": [
	{"kinds": [1059], "tags": [{"name": "p", "required": true, "max": 1, "value": {"hex": 64}}]},
	{"kinds": [21059], "others": "refuse", "tags": [
		{"name": "p", "required": true, "max": 1, "value": {"hex": 64}},
		{"name": "expiration", "max": 1}
	]}
]}}`

// The answers the mailbox's rule gives, with rule references.
const (
	missingP   = "invalid: a required tag is missing [tags.missing@p]"
	malformedP = "invalid: a tag's value is malformed [tags.malformed@p]"
	tooManyP   = "invalid: a tag is given too many times [tags.too-many@p]"
	otherTag   = "invalid: a tag this kind doesn't take [tags.other]"
)

func TestTagsTakesAMailboxsShapes(t *testing.T) {
	c := built(t, true, mailbox)
	tests := []struct {
		name  string
		kind  nostr.Kind
		tags  [][]string
		wants string
	}{
		{"a gift wrap to one recipient", 1059, [][]string{{"p", recipient}}, ""},
		{"with a relay the recipient reads", 1059, [][]string{{"p", recipient, "wss://relay.example.org"}}, ""},
		{"with a tag its shape doesn't name", 1059, [][]string{{"p", recipient}, {"alt", "a message"}}, ""},
		{"to no one", 1059, nil, missingP},
		{"to two recipients", 1059, [][]string{{"p", recipient}, {"p", recipient}}, tooManyP},
		{"to a key in capitals", 1059, [][]string{{"p", strings.ToUpper(recipient)}}, malformedP},
		{"to a key a digit short", 1059, [][]string{{"p", recipient[1:]}}, malformedP},
		{"to a p tag with no value", 1059, [][]string{{"p"}}, malformedP},
		{"a signal to one recipient", 21059, [][]string{{"p", recipient}}, ""},
		{"a signal with an expiration", 21059, [][]string{{"p", recipient}, {"expiration", "1700000030"}}, ""},
		{"a signal with two expirations", 21059, [][]string{{"p", recipient}, {"expiration", "1"}, {"expiration", "2"}},
			"invalid: a tag is given too many times [tags.too-many@expiration]"},
		{"a signal with a tag its shape doesn't name", 21059, [][]string{{"p", recipient}, {"alt", "a"}}, otherTag},
		{"a signal to no one", 21059, [][]string{{"expiration", "1"}}, missingP},
		{"the first fault in the event's order", 21059, [][]string{{"alt", "a"}, {"p", "a"}}, otherTag},
		{"a kind no shape lists", 1, [][]string{{"p"}, {"p"}}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := nostr.Event{CreatedAt: now.Unix(), Kind: test.kind, Tags: test.tags, Content: "sealed"}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestTagsChecksEachValueRule(t *testing.T) {
	// Each kind's shape checks the value of its tag "v" with one rule, but kind 10's, with two.
	const text = `{"v": 1, "reasons": {"ruleRefs": true}, "sets": {"markets": ["north", "south"]}, "rules": [
	{"rule": "tags", "options": {"shapes": [
		{"kinds": [1], "tags": [{"name": "v", "value": {"hex": 4}}]},
		{"kinds": [2], "tags": [{"name": "v", "value": {"int": [0, 65535]}}]},
		{"kinds": [3], "tags": [{"name": "v", "value": {"int": [-10, 10]}}]},
		{"kinds": [4], "tags": [{"name": "v", "value": {"enum": ["sell", "buy"]}}]},
		{"kinds": [5], "tags": [{"name": "v", "value": {"re": "[a-z]{1,3}|[0-9]{2}"}}]},
		{"kinds": [6], "tags": [{"name": "v", "value": {"url": ["https://media.example.org/photos/"]}}]},
		{"kinds": [7], "tags": [{"name": "v", "value": {"set": "@markets"}}]},
		{"kinds": [8], "tags": [{"name": "v", "value": {"set": "@lists/colours.txt"}}]},
		{"kinds": [9], "tags": [{"name": "v", "value": {"len": [2, 4]}}]},
		{"kinds": [10], "tags": [{"name": "v", "value": {"len": [1, 3], "enum": ["a", "abcd"]}}]}
	]}}]}`
	files := fstest.MapFS{"lists/colours.txt": {Data: []byte("# colours\nteal\n\n  navy  \n")}}
	c, err := buildProfile(text, files)
	if err != nil {
		t.Fatalf("the profile didn't build: %v", err)
	}
	tests := []struct {
		name  string
		kind  nostr.Kind
		value string
		takes bool
	}{
		{"hex: four lowercase digits", 1, "00ff", true},
		{"hex: in capitals", 1, "00FF", false},
		{"hex: a digit short", 1, "0ff", false},
		{"hex: a digit over", 1, "00fff", false},
		{"hex: a letter past f", 1, "00fg", false},
		{"int: the least", 2, "0", true},
		{"int: the most", 2, "65535", true},
		{"int: one over the most", 2, "65536", false},
		{"int: one below the least", 2, "-1", false},
		{"int: a leading zero", 2, "01", false},
		{"int: a plus", 2, "+1", false},
		{"int: a fraction", 2, "1.0", false},
		{"int: no digits", 2, "", false},
		{"int: more than 64 bits hold", 2, "99999999999999999999", false},
		{"int: a negative least", 3, "-10", true},
		{"int: a negative inside", 3, "-3", true},
		{"int: one below a negative least", 3, "-11", false},
		{"int: minus zero", 3, "-0", false},
		{"int: zero inside", 3, "0", true},
		{"enum: a value listed", 4, "buy", true},
		{"enum: in another case", 4, "Buy", false},
		{"enum: a value not listed", 4, "rent", false},
		{"re: a whole match of one side", 5, "abc", true},
		{"re: a whole match of the other", 5, "42", true},
		{"re: one side matching only the start", 5, "abc42", false},
		{"re: one side matching only the end", 5, "abcd42", false},
		{"re: a line's end after a match", 5, "ab\n", false},
		{"url: in the folder", 6, "https://media.example.org/photos/a.jpg", true},
		{"url: with a query", 6, "https://media.example.org/photos/a.jpg?w=200", true},
		{"url: another folder on the server", 6, "https://media.example.org/other/a.jpg", false},
		{"url: a server whose name starts the same", 6, "https://media.example.org.example.net/photos/a.jpg", false},
		{"url: another scheme", 6, "http://media.example.org/photos/a.jpg", false},
		{"url: the folder without its slash", 6, "https://media.example.org/photos", false},
		{"url: a control character", 6, "https://media.example.org/photos/a\x7f.jpg", false},
		{"url: a name with dots in it", 6, "https://media.example.org/photos/a..b.jpg", true},
		{"url: a dot segment out of the folder", 6, "https://media.example.org/photos/../other/a.jpg", false},
		{"url: a dot segment in percents", 6, "https://media.example.org/photos/%2E%2e/other/a.jpg", false},
		{"url: a dot segment that stays", 6, "https://media.example.org/photos/./a.jpg", false},
		{"url: a backslash, a slash to a browser", 6, `https://media.example.org/photos/..\other/a.jpg`, false},
		{"url: a dot segment and a space at the end, which a browser drops", 6,
			"https://media.example.org/photos/.. ", false},
		{"set: a value of the profile's set", 7, "north", true},
		{"set: a value not in it", 7, "east", false},
		{"set: a line of a list file", 8, "teal", true},
		{"set: a line of a list file, spaces around it", 8, "navy", true},
		{"set: a comment's line", 8, "# colours", false},
		{"set: a value not in the list file", 8, "red", false},
		{"len: the shortest", 9, "ab", true},
		{"len: the longest", 9, "abcd", true},
		{"len: four code points of three bytes each", 9, "धधधध", true},
		{"len: one short", 9, "a", false},
		{"len: one over", 9, "abcde", false},
		{"two checks, both met", 10, "a", true},
		{"two checks, one not", 10, "abcd", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := nostr.Event{CreatedAt: now.Unix(), Kind: test.kind, Tags: [][]string{{"v", test.value}}}
			wants := ""
			if !test.takes {
				wants = "invalid: a tag's value is malformed [tags.malformed@v]"
			}
			if got := answer(c, event, now); got != wants {
				t.Errorf("answered %q, want %q", got, wants)
			}
		})
	}
}

func TestTagsTakesAnIdentifierThatFitsAnAddress(t *testing.T) {
	// An address is "30402:", its author's 64 hex digits, ":" and its d: with a d of at most 57 letters, digits, "_"
	// and "-", it takes at most 128 bytes, the longest ID the kits give a record.
	const listing = `{"rule": "tags", "options": {"shapes": [{"kinds": [30402], "tags": [
		{"name": "d", "required": true, "max": 1, "value": {"re": "^[A-Za-z0-9_-]{1,57}$"}}]}]}}`
	c := built(t, true, listing)
	longest := strings.Repeat("aZ0_-", 11) + "Ab"
	author := policytest.NewSender("alice").Signer.PublicKey()
	if length := len(nostr.Address{Kind: 30402, PubKey: author, Identifier: longest}.String()); length != 128 {
		t.Fatalf("the longest d makes an address of %d bytes, want 128", length)
	}
	tests := []struct {
		name  string
		tags  [][]string
		wants string
	}{
		{"the longest d", [][]string{{"d", longest}}, ""},
		{"a d a letter longer", [][]string{{"d", longest + "c"}},
			"invalid: a tag's value is malformed [tags.malformed@d]"},
		{"an empty d", [][]string{{"d", ""}}, "invalid: a tag's value is malformed [tags.malformed@d]"},
		{"a d with a space", [][]string{{"d", "a b"}}, "invalid: a tag's value is malformed [tags.malformed@d]"},
		{"no d", nil, "invalid: a required tag is missing [tags.missing@d]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := nostr.Event{CreatedAt: now.Unix(), Kind: 30402, Tags: test.tags, Content: "a listing"}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestTagsWordsAndFields(t *testing.T) {
	const worded = `{"rule": "tags", "options": {"id": "shape", "shapes": [{"kinds": [1], "others": "refuse",
		"words": {"missing": "say who it's for", "tooMany": "a tag given too often", "malformed": "not a key",
		"other": "only a recipient"},
		"tags": [{"name": "p", "required": true, "max": 1, "value": {"hex": 64}}, {"name": "Topic", "max": 1}]}]}}`
	tests := []struct {
		name  string
		refs  bool
		tags  [][]string
		wants string
	}{
		{"missing, in the shape's words", true, nil, "invalid: say who it's for [shape.missing@p]"},
		{"too many, in the shape's words", true, [][]string{{"p", recipient}, {"p", recipient}},
			"invalid: a tag given too often [shape.too-many@p]"},
		{"malformed, in the shape's words", true, [][]string{{"p", "a"}}, "invalid: not a key [shape.malformed@p]"},
		{"another tag, in the shape's words", true, [][]string{{"p", recipient}, {"t", "a"}},
			"invalid: only a recipient [shape.other]"},
		{"a name that can't be a field gives none", true, [][]string{{"p", recipient}, {"Topic", "a"}, {"Topic", "b"}},
			"invalid: a tag given too often [shape.too-many]"},
		{"without rule references", false, nil, "invalid: say who it's for"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, test.refs, worded)
			event := nostr.Event{CreatedAt: now.Unix(), Kind: 1, Tags: test.tags}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestTagsRefusesOptions(t *testing.T) {
	const at = "$.rules[0].options.shapes[0]"
	shapeOf := func(tags string) string {
		return `{"rule": "tags", "options": {"shapes": [{"kinds": [1], "tags": [` + tags + `]}]}}`
	}
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"no shapes", `{"rule": "tags", "options": {"shapes": []}}`,
			[]string{"$.rules[0].options.shapes: no shapes"}},
		{"a shape that asks nothing", `{"rule": "tags", "options": {"shapes": [{"kinds": [1]}]}}`,
			[]string{at + ": a shape that asks nothing of its tags"}},
		{"others that are neither allow nor refuse",
			`{"rule": "tags", "options": {"shapes": [{"kinds": [1], "others": "deny"}]}}`,
			[]string{at + ".others: others that aren't allow or refuse"}},
		{"a tag with no name, one named twice, and a max below 1",
			shapeOf(`{"name": ""}, {"name": "p"}, {"name": "p"}, {"name": "e", "max": 0}`), []string{
				at + ".tags[0].name: a tag with no name",
				at + ".tags[2].name: a tag an earlier rule of the shape names",
				at + ".tags[3].max: a max below 1",
			}},
		{"a value rule with no check", shapeOf(`{"name": "v", "value": {}}`),
			[]string{at + ".tags[0].value: a value rule with no check"}},
		{"value rules out of their range", shapeOf(`{"name": "v", "value": {"hex": 0, "int": [5, 1], "len": [-1, 3]}},
			{"name": "w", "value": {"len": [3, 1]}}`), []string{
			at + ".tags[0].value.hex: a count of digits below 1",
			at + ".tags[0].value.int: a range whose least is above its most",
			at + ".tags[0].value.len: a count below 0",
			at + ".tags[1].value.len: a range whose least is above its most",
		}},
		{"empty lists", shapeOf(`{"name": "v", "value": {"enum": [], "url": []}}`), []string{
			at + ".tags[0].value.enum: no values",
			at + ".tags[0].value.url: no values",
		}},
		{"a pattern RE2 doesn't read, and one that would break out of its anchors",
			shapeOf(`{"name": "v", "value": {"re": "(a"}}, {"name": "w", "value": {"re": "a)|(b"}}`), []string{
				at + ".tags[0].value.re: not an RE2 pattern",
				at + ".tags[1].value.re: not an RE2 pattern",
			}},
		{"prefixes that aren't a server's folder",
			shapeOf(`{"name": "v", "value": {"url": ["https://media.example.org", "media.example.org/",
				"https://user@media.example.org/", "https://media.example.org/?a=1/",
				"https://media.example.org/a/"]}}`),
			[]string{
				at + ".tags[0].value.url[0]: a prefix that isn't a server's folder, ending in a slash",
				at + ".tags[0].value.url[1]: a prefix that isn't a server's folder, ending in a slash",
				at + ".tags[0].value.url[2]: a prefix that isn't a server's folder, ending in a slash",
				at + ".tags[0].value.url[3]: a prefix that isn't a server's folder, ending in a slash",
			}},
		{"a set that names nothing", shapeOf(`{"name": "v", "value": {"set": "@nowhere"}}`),
			[]string{at + ".tags[0].value.set: a reference to no set and no list file beside the profile"}},
		{"a list file with no values", shapeOf(`{"name": "v", "value": {"set": "@lists/empty.txt"}}`),
			[]string{at + ".tags[0].value.set: no values"}},
		{"a kind in two shapes", `{"rule": "tags", "options": {"shapes": [{"kinds": [1, 2], "others": "refuse"},
			{"kinds": [2], "others": "refuse"}]}}`,
			[]string{"$.rules[0].options.shapes[1].kinds[0]: a kind the rule lists twice"}},
		{"words a client can't read", `{"rule": "tags", "options": {"shapes": [{"kinds": [1], "others": "refuse",
			"words": {"other": ""}}, {"kinds": [2], "others": "refuse", "words": {"missing": "missing [tags]"}}]}}`,
			[]string{"$.rules[0].options.shapes[1].words.missing: " +
				"words that aren't one line a client reads as a reason's"}},
	}
	files := fstest.MapFS{"lists/empty.txt": {Data: []byte("# nothing yet\n\n")}}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, files, test.wants, test.rule)
		})
	}
}
