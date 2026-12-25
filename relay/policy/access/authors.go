package access

import (
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// AuthorsOptions are the authors rule's options, as a profile gives them:
//
//	{"authors": [
//	  {"kinds": [1985], "allow": "@moderators"},
//	  {"kinds": [30078], "allow": "@operators"}
//	]}
//
// takes labels only from the keys in the list file "moderators" beside the profile, and an app's documents only from
// those in "operators".
//
// The lists are read as the profile is built, so a key added to a list, or taken off it, counts from the relay's
// next build of its profile, not from the list's change.
type AuthorsOptions struct {
	// ID names the rule in its chain; "authors" when it's empty.
	ID string `json:"id"`
	// Authors are the lists of who may, or may not, write some kinds. An event meets every list of its kind, in the
	// order they're given.
	Authors []KindAuthors `json:"authors"`
	// Words are the refusals' words.
	Words AuthorsWords `json:"words"`
}

// KindAuthors are the keys that alone may write some kinds, or that may not. It gives either Allow or Deny.
type KindAuthors struct {
	// Kinds are the kinds the list applies to.
	Kinds []nostr.Kind `json:"kinds"`
	// Allow names the keys that alone may write the kinds: a list file beside the profile, one public key a line, as
	// 64 lowercase hex digits; a blank line and a line starting with "#" hold none.
	Allow config.Ref `json:"allow"`
	// Deny names the keys that may not write the kinds, as Allow names them.
	Deny config.Ref `json:"deny"`
}

// AuthorsWords are an authors rule's refusals' words.
type AuthorsWords struct {
	// Allow refuses a key an allow list doesn't hold: "only some authors may write this kind" when it's empty.
	Allow string `json:"allow"`
	// Deny refuses a key a deny list holds: "this author may not write this kind" when it's empty.
	Deny string `json:"deny"`
}

// The words an authors rule gives when its options give none.
const (
	defaultAllowWords = "only some authors may write this kind"
	defaultDenyWords  = "this author may not write this kind"
)

// authors is the rule that takes an event of a kind only from the keys a list allows, and refuses one from the keys a
// list denies. It refuses a key an allow list doesn't hold as restricted, with the rule "<id>.allow", since the relay
// takes the kind from no one else; and a key a deny list holds as blocked, with "<id>.deny".
type authors struct {
	id    string
	lists []authorList
	words AuthorsWords
}

// authorList is one of an authors rule's lists, as it checks it.
type authorList struct {
	kinds []nostr.Kind
	keys  map[string]bool
	allow bool // whether the list holds the only keys that may write its kinds, rather than keys that may not
}

// newAuthors makes an authors rule from its options, refusing at its path each that is wrong.
func newAuthors(o *profile.Options) policy.Rule {
	var options AuthorsOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Authors) == 0 {
		o.Refuse("$.authors", NoAuthors)
	}
	r := &authors{id: or(options.ID, "authors"), words: AuthorsWords{
		Allow: or(options.Words.Allow, defaultAllowWords),
		Deny:  or(options.Words.Deny, defaultDenyWords),
	}}
	for index, given := range options.Authors {
		at := "$.authors[" + strconv.Itoa(index) + "]"
		checkKinds(o, at+".kinds", given.Kinds)
		allows, denies := given.Allow != config.Ref{}, given.Deny != config.Ref{}
		if allows == denies {
			o.Refuse(at, AllowOrDeny)
			continue
		}
		list, field := given.Allow, ".allow"
		if denies {
			list, field = given.Deny, ".deny"
		}
		keys, isRead := ReadKeys(o, at+field, list)
		if isRead {
			r.lists = append(r.lists, authorList{kinds: slices.Clone(given.Kinds), keys: keys, allow: allows})
		}
	}
	if options.Words.Allow != "" {
		o.Words("$.words.allow", options.Words.Allow)
	}
	if options.Words.Deny != "" {
		o.Words("$.words.deny", options.Words.Deny)
	}
	return r
}

// ID names the rule in its chain.
func (r *authors) ID() string {
	return r.id
}

// Check refuses an event of a list's kind that the list doesn't take from its author: the first, in the order the
// options give them. It has no opinion on any other event.
func (r *authors) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	for _, list := range r.lists {
		if !slices.Contains(list.kinds, in.Event.Kind) || list.keys[in.Event.PubKey] == list.allow {
			continue
		}
		if list.allow {
			return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeRestricted,
				Words: r.words.Allow, Rule: r.id + ".allow"}}, true
		}
		return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
			Words: r.words.Deny, Rule: r.id + ".deny"}}, true
	}
	return policy.Verdict{}, false
}

// ReadKeys reads the keys list names, at path under a rule's options, as every rule that names keys by a list reads
// them: a list file beside the profile, one public key a line, as 64 lowercase hex digits, a blank line and a line
// starting with "#" holding none; or a set of the profile's, which holds none, since a profile refuses a value shaped
// like a key. It gives each key the list holds, and refuses, at path, a list that names nothing
// (profile.UnknownReference) and one with a value that isn't a key (BadKey), reporting whether it read the list.
func ReadKeys(o *profile.Options, path string, list config.Ref) (map[string]bool, bool) {
	found, isFound := o.Reference(path, list)
	if !isFound {
		return nil, false
	}
	values := found.Values
	if found.Set == "" {
		values = listLines(found.Data)
	}
	keys := make(map[string]bool, len(values))
	for _, value := range values {
		if !isKey(value) {
			o.Refuse(path, BadKey)
			return nil, false
		}
		keys[value] = true
	}
	return keys, true
}

// listLines are the values of a list file: its lines, without the spaces around them, leaving out blank lines and
// those starting with "#".
func listLines(data []byte) []string {
	var values []string
	for line := range strings.Lines(string(data)) {
		if value := strings.TrimSpace(line); value != "" && !strings.HasPrefix(value, "#") {
			values = append(values, value)
		}
	}
	return values
}

// isKey reports whether text is a public key as an event names its author: 64 lowercase hex digits.
func isKey(text string) bool {
	return len(text) == 64 && strings.Trim(text, "0123456789abcdef") == ""
}
