package listing

import (
	"errors"
	"net/url"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What NewMediaURLs refuses a configuration with, beside NoKinds and BadTag.
const (
	// NoPrefixes is a MediaURLs with no blob server.
	NoPrefixes strict.Problem = "no prefixes"
	// BadPrefix is a blob server's prefix that isn't an http or https URL with a host, no user, no query and no
	// fragment, ending in a slash.
	BadPrefix strict.Problem = "a prefix that isn't a server's folder, ending in a slash"
	// BadMax is a most photos below 1.
	BadMax strict.Problem = "a most below 1"
)

// MediaURLsConfig configures a MediaURLs. Its fields' JSON names are its options' in a profile.
type MediaURLsConfig struct {
	// ID names the rule in its chain; "mediaurls" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the events it reads.
	Kinds []nostr.Kind `json:"kinds"`
	// Tags are the tags it reads photos from: "image", and "imeta" for NIP-92's url fields; both when it's empty.
	Tags []string `json:"tags"`
	// Prefixes are the folders of the blob servers photos are on, each an http or https URL with a host, ending in a
	// slash, such as "https://blobs.example.org/".
	Prefixes []string `json:"prefixes"`
	// Max is the most photos an event may have, counting each address once, from 1.
	Max int `json:"max"`
	// HashInPath requires each photo's address to be its prefix, then the photo's SHA-256 in lowercase hex, and
	// perhaps an extension, so a ban by hash finds it.
	HashInPath bool `json:"hashInPath"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words MediaURLsWords `json:"words"`
}

// MediaURLsWords are a MediaURLs' refusals' words.
type MediaURLsWords struct {
	// Host refuses a photo on no server the rule takes: "a photo isn't on an accepted photo server".
	Host string `json:"host"`
	// Hash refuses a photo whose address isn't its hash: "a photo's address isn't its hash".
	Hash string `json:"hash"`
	// Max refuses more photos than the rule takes: "too many photos".
	Max string `json:"max"`
}

// MediaURLs is the rule that takes an event's photos only on the app's blob servers: each photo's address one of
// the rule's prefixes, then, when the rule requires it, the photo's SHA-256 in lowercase hex and perhaps an extension
// of 1 to 8 lowercase ASCII letters and digits ("<hash>.jpg"), with no query, fragment or folder; and at most the
// rule's most photos, each address counted once, as a photo given by an image and an imeta is one photo. It refuses,
// as invalid, at the tag that gave the photo:
//
//   - with "<id>.host": a photo that isn't an http or https URL (as package nip99 reads image and imeta), or isn't on
//     one of the prefixes;
//   - with "<id>.hash": a photo whose address after its prefix isn't its hash;
//   - with "<id>.max": the first photo past the most.
type MediaURLs struct {
	rule
	tags       []string
	prefixes   []string
	max        int
	hashInPath bool
	words      MediaURLsWords
}

// The words a MediaURLs gives when its configuration gives none.
const (
	defaultHostWords = "a photo isn't on an accepted photo server"
	defaultHashWords = "a photo's address isn't its hash"
	defaultMaxWords  = "too many photos"
)

// NewMediaURLs makes a MediaURLs. It refuses, as a strict.Errors: no kinds (NoKinds, at $.kinds); a tag other than
// image and imeta, or one given twice (BadTag, at its path in $.tags); no prefixes (NoPrefixes, at $.prefixes), or
// one that isn't an http or https URL with a host and no user, query or fragment, ending in a slash (BadPrefix, at its
// path); and a most below 1 (BadMax, at $.max).
func NewMediaURLs(c MediaURLsConfig) (*MediaURLs, error) {
	var refusals strict.Collector
	r := newRule(c.ID, "mediaurls", c.Kinds, &refusals)
	tags := c.Tags
	if len(tags) == 0 {
		tags = []string{"image", "imeta"}
	}
	for index, tag := range tags {
		if tag != "image" && tag != "imeta" || slices.Contains(tags[:index], tag) {
			refusals.Refuse("$.tags["+strconv.Itoa(index)+"]", BadTag)
		}
	}
	if len(c.Prefixes) == 0 {
		refusals.Refuse("$.prefixes", NoPrefixes)
	}
	for index, prefix := range c.Prefixes {
		if !isFolder(prefix) {
			refusals.Refuse("$.prefixes["+strconv.Itoa(index)+"]", BadPrefix)
		}
	}
	if c.Max < 1 {
		refusals.Refuse("$.max", BadMax)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	words := MediaURLsWords{
		Host: or(c.Words.Host, defaultHostWords),
		Hash: or(c.Words.Hash, defaultHashWords),
		Max:  or(c.Words.Max, defaultMaxWords),
	}
	return &MediaURLs{rule: r, tags: slices.Clone(tags), prefixes: slices.Clone(c.Prefixes), max: c.Max,
		hashInPath: c.HashInPath, words: words}, nil
}

// isFolder reports whether prefix is a server's folder: an http or https URL with a host, no user, no query and no
// fragment, ending in a slash, so a photo's address that starts with it is on that server and in that folder.
func isFolder(prefix string) bool {
	address, err := url.Parse(prefix)
	return err == nil && (address.Scheme == "https" || address.Scheme == "http") && address.Host != "" &&
		address.User == nil && address.Opaque == "" && !strings.ContainsAny(prefix, "?#") &&
		strings.HasSuffix(prefix, "/")
}

// Check refuses an event of the rule's kinds with a photo off the rule's servers or not named by its hash, or with
// too many photos, and has no opinion on any other event.
func (r *MediaURLs) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if !r.reads(in.Event.Kind) {
		return policy.Verdict{}, false
	}
	l, err := nip99.Read(in.Event)
	faults, _ := errors.AsType[nip99.Errors](err)
	for _, tag := range r.tags {
		if _, bad := faults.Of(tag); bad {
			return r.refuse(r.words.Host, "host", tag)
		}
	}
	var photos []string // each address once
	for _, image := range l.Images {
		if !slices.Contains(r.tags, image.Tag) {
			continue
		}
		name, onServer := r.name(image.URL)
		switch {
		case !onServer:
			return r.refuse(r.words.Host, "host", image.Tag)
		case r.hashInPath && !isHashName(name):
			return r.refuse(r.words.Hash, "hash", image.Tag)
		case slices.Contains(photos, image.URL):
			continue
		case len(photos) == r.max:
			return r.refuse(r.words.Max, "max", image.Tag)
		}
		photos = append(photos, image.URL)
	}
	return policy.Verdict{}, false
}

// name is what follows the prefix a photo's address starts with, and false when it starts with none.
func (r *MediaURLs) name(address string) (string, bool) {
	for _, prefix := range r.prefixes {
		if name, found := strings.CutPrefix(address, prefix); found {
			return name, true
		}
	}
	return "", false
}

// isHashName reports whether name is a photo's SHA-256 in lowercase hex, perhaps with an extension of 1 to 8
// lowercase ASCII letters and digits after a point.
func isHashName(name string) bool {
	hash, extension, hasExtension := strings.Cut(name, ".")
	if len(hash) != 64 || hasExtension && (extension == "" || len(extension) > 8) {
		return false
	}
	for _, c := range []byte(hash) {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	for _, c := range []byte(extension) {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'z') {
			return false
		}
	}
	return true
}
