package access

import (
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// BansOptions are the bans rule's options, as a profile gives them. The rule reads the ban list the relay's Facts
// keep (policy.Facts.Bans), which they reload as its file changes, so the options name no file:
//
//	{"hashTags": ["image", "imeta"], "shadowKeys": false}
type BansOptions struct {
	// ID names the rule in its chain; "bans" when it's empty.
	ID string `json:"id"`
	// HashTags name the tags whose values name blobs by their SHA-256, as a photo's URL on a blob server does
	// ("https://…/<sha256>.jpg") and an imeta tag's x does: ["image", "imeta"] when it's left out, and none when it's
	// empty. A hash is read only as 64 hex digits standing alone, so one written another way, percent-encoded in a
	// URL say, isn't: a profile that bans photos also takes their URLs only with the hash as their path, as the
	// listing rules' mediaurls does with hashInPath.
	HashTags []string `json:"hashTags"`
	// ShadowKeys answers a banned key's events as though the relay stored them (policy.ShadowReject), so the key's
	// owner isn't told it's banned. Off, it refuses them as every other ban.
	ShadowKeys bool `json:"shadowKeys"`
	// Words are the refusal's words: "banned by the relay's moderators" when it's empty.
	Words string `json:"words"`
}

// defaultBansWords are a bans refusal's words when its options give none.
const defaultBansWords = "banned by the relay's moderators"

// defaultHashTags are the tags a bans rule reads blobs' hashes in when its options leave them out: a listing's photos
// (NIP-99's image) and media's metadata (NIP-92's imeta).
func defaultHashTags() []string {
	return []string{"image", "imeta"}
}

// hashDigits is how many hex digits a blob's SHA-256 is written in.
const hashDigits = 64

// bansRule is the rule that refuses what the relay's ban list bans at the time it decides, as blocked, with the rule
// "<id>." and the entry's subject:
//
//   - "key": an event by a banned key, whatever its kind, a request to vanish (NIP-62) too, since a ban list refuses
//     a banned key everywhere; refused in silence instead when the options shadow keys;
//   - "vanished": an event by a key that vanished, dated before it vanished (NIP-62); its later events are taken;
//   - "address": an event at a banned address, every version of it;
//   - "event": a banned event;
//   - "hash": an event that names a banned blob in a tag it reads, the field being that tag.
//
// A lifted or lapsed ban bans nothing. A hold on an event is the hold rule's to answer, and a network or a device is
// banned where its address is known, at the gate: the write policy sees neither.
type bansRule struct {
	id         string
	hashTags   []string
	shadowKeys bool
	words      string
}

// newBans makes a bans rule from its options, refusing at its path each that is wrong.
func newBans(o *profile.Options) policy.Rule {
	options := BansOptions{HashTags: defaultHashTags()}
	if !o.Decode(&options) {
		return nil
	}
	for index, tag := range options.HashTags {
		if tag == "" {
			o.Refuse("$.hashTags["+strconv.Itoa(index)+"]", BadTag)
		}
	}
	if options.Words != "" {
		o.Words("$.words", options.Words)
	}
	return &bansRule{id: or(options.ID, "bans"), hashTags: slices.Clone(options.HashTags),
		shadowKeys: options.ShadowKeys, words: or(options.Words, defaultBansWords)}
}

// ID names the rule in its chain.
func (r *bansRule) ID() string {
	return r.id
}

// Check refuses an event the ban list in f bans at in.Now, and has no opinion on any other event.
func (r *bansRule) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	list := f.Bans()
	if entry, isBanned := list.MatchEvent(in.Event, in.Now); isBanned && entry.Subject != bans.Held {
		action := policy.Reject
		if entry.Subject == bans.Key && r.shadowKeys {
			action = policy.ShadowReject
		}
		return r.refuse(action, string(entry.Subject), "")
	}
	for _, tag := range in.Event.Tags {
		if len(tag) < 2 || !slices.Contains(r.hashTags, tag[0]) {
			continue
		}
		for _, value := range tag[1:] {
			for _, hash := range hashesIn(value) {
				if _, isBanned := list.Match(bans.Hash, hash, in.Now); isBanned {
					return r.refuse(policy.Reject, string(bans.Hash), tag[0])
				}
			}
		}
	}
	return policy.Verdict{}, false
}

// refuse is the verdict that refuses an event for a ban of subject, found in field.
func (r *bansRule) refuse(action policy.Action, subject, field string) (policy.Verdict, bool) {
	return policy.Verdict{Action: action, Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: r.words,
		Rule: r.id + "." + subject, Field: field}}, true
}

// hashesIn finds the blobs' hashes a tag's value names, in lower case, as a ban list writes them: each run of exactly
// 64 hex digits, in either case, with neither a letter nor a digit right before or after it, as a hash sits in a
// URL's path or after an imeta tag's "x ". A hash in upper case names the same blob, so it's banned as well.
func hashesIn(value string) []string {
	var hashes []string
	start := -1
	for at := 0; at <= len(value); at++ {
		if at < len(value) && isHexDigit(value[at]) {
			if start < 0 {
				start = at
			}
			continue
		}
		if start >= 0 && at-start == hashDigits && (start == 0 || !isAlphanumeric(value[start-1])) &&
			(at == len(value) || !isAlphanumeric(value[at])) {
			hashes = append(hashes, strings.ToLower(value[start:at]))
		}
		start = -1
	}
	return hashes
}

// isHexDigit reports whether c is a hex digit, in either case.
func isHexDigit(c byte) bool {
	return '0' <= c && c <= '9' || 'a' <= c && c <= 'f' || 'A' <= c && c <= 'F'
}

// isAlphanumeric reports whether c is an ASCII letter or digit.
func isAlphanumeric(c byte) bool {
	return '0' <= c && c <= '9' || 'a' <= c && c <= 'z' || 'A' <= c && c <= 'Z'
}
