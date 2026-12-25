package access_test

import (
	"errors"
	"slices"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The kinds the authors tests name: a label (NIP-32), an app's document (NIP-78) and a note.
const (
	labelKind    nostr.Kind = 1985
	documentKind nostr.Kind = 30078
	noteKind     nostr.Kind = 1
)

// keyLists are the list files the authors tests' profiles name: alice moderates, carol operates, and bob is denied.
// A list holds one key a line, and may hold blank lines, comments and spaces around a key.
var keyLists = map[string]string{
	"moderators":   alice + "\n",
	"operators":    "# the relay's operators\n\n  " + carol + "  \r\n",
	"lists/denied": bob,
}

func TestAuthorsTakeAKindOnlyFromItsAuthors(t *testing.T) {
	const options = `{"authors":[` +
		`{"kinds":[1985],"allow":"@moderators"},` +
		`{"kinds":[30078],"allow":"@operators"},` +
		`{"kinds":[1,1985],"deny":"@lists/denied"}]}`
	const onlySome = "restricted: only some authors may write this kind [authors.allow]"
	const denied = "blocked: this author may not write this kind [authors.deny]"
	tests := []struct {
		name   string
		author string
		kind   nostr.Kind
		want   string
	}{
		{"a moderator's label", alice, labelKind, ""},
		{"a label from a key that doesn't moderate", carol, labelKind, onlySome},
		{"an operator's document", carol, documentKind, ""},
		{"a document from a moderator who doesn't operate", alice, documentKind, onlySome},
		{"a note from anyone not denied", carol, noteKind, ""},
		{"a note from a denied key", bob, noteKind, denied},
		{"every list of a kind applies, in order", bob, labelKind, onlySome},
		{"a kind no list names", bob, 30402, ""},
	}
	c := chainOf(t, keyLists, step{"authors", options})
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			ev := by(test.author, event(test.kind, sixteenBits))
			if got := answer(c, input(ev, "network:a", noon), &policytest.Facts{}); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestAuthorsGiveTheProfilesWordsAndID(t *testing.T) {
	const options = `{"id":"writers","authors":[{"kinds":[1985],"allow":"@moderators"},` +
		`{"kinds":[1],"deny":"@lists/denied"}],"words":{"allow":"moderators only","deny":"not from you"}}`
	c := chainOf(t, keyLists, step{"authors", options})
	tests := []struct {
		name string
		ev   nostr.Event
		want string
	}{
		{"an allow list's", by(carol, event(labelKind, sixteenBits)), "restricted: moderators only [writers.allow]"},
		{"a deny list's", by(bob, event(noteKind, sixteenBits)), "blocked: not from you [writers.deny]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := answer(c, input(test.ev, "network:a", noon), &policytest.Facts{}); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestAuthorsRefuseOptionsAtTheirPaths(t *testing.T) {
	const at = "$.rules[0].options"
	files := map[string]string{"moderators": alice, "notkeys": "alice\n", "upper": "A1" + alice[2:]}
	checkRefusals(t, "authors", files, []refusalTest{
		{"a missing list, after one that's there", `{"authors":[{"kinds":[1985],"allow":"@moderators"},` +
			`{"kinds":[30078],"allow":"@operators"}]}`,
			strict.Errors{{Path: at + ".authors[1].allow", Problem: profile.UnknownReference}}},
		{"no lists", `{}`, strict.Errors{{Path: at + ".authors", Problem: access.NoAuthors}}},
		{"a list with no kinds", `{"authors":[{"allow":"@moderators"}]}`,
			strict.Errors{{Path: at + ".authors[0].kinds", Problem: access.NoKinds}}},
		{"a kind past NIP-01's 65,535, as a mistyped 30078", `{"authors":[{"kinds":[300780],"allow":"@moderators"}]}`,
			strict.Errors{{Path: at + ".authors[0].kinds[0]", Problem: nostr.OutOfRange}}},
		{"a list that neither allows nor denies", `{"authors":[{"kinds":[1]}]}`,
			strict.Errors{{Path: at + ".authors[0]", Problem: access.AllowOrDeny}}},
		{"a list that both allows and denies", `{"authors":[{"kinds":[1],"allow":"@moderators","deny":"@moderators"}]}`,
			strict.Errors{{Path: at + ".authors[0]", Problem: access.AllowOrDeny}}},
		{"a list file of names", `{"authors":[{"kinds":[1],"deny":"@notkeys"}]}`,
			strict.Errors{{Path: at + ".authors[0].deny", Problem: access.BadKey}}},
		{"a key in upper case", `{"authors":[{"kinds":[1],"allow":"@upper"}]}`,
			strict.Errors{{Path: at + ".authors[0].allow", Problem: access.BadKey}}},
		{"words that aren't one line", `{"authors":[{"kinds":[1],"allow":"@moderators"}],"words":{"deny":"a\nb"}}`,
			strict.Errors{{Path: at + ".words.deny", Problem: profile.BadWords}}},
		{"a reference that isn't one", `{"authors":[{"kinds":[1],"allow":"moderators"}]}`,
			strict.Errors{{Path: at + ".authors[0].allow", Problem: config.BadRef}}},
	})
}

func TestAuthorsTakeNoKeysFromAProfilesSet(t *testing.T) {
	// A profile can't hold keys (config.RefuseInlineKeys), so a set it names holds none: its values are refused.
	const document = `{"v":1,"sets":{"moderators":["alice"]},"rules":[` +
		`{"rule":"authors","options":{"authors":[{"kinds":[1985],"allow":"@moderators"}]}}]}`
	p, err := profile.Load(fstest.MapFS{profileFile: {Data: []byte(document)}}, profileFile)
	if err != nil {
		t.Fatal(err)
	}
	var r profile.Registry
	access.Register(&r)
	_, err = profile.Build(p, profile.Deps{Rules: &r})
	want := strict.Errors{{Path: "$.rules[0].options.authors[0].allow", Problem: access.BadKey}}
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}
