package listing_test

import (
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The words a MediaURLs gives when its profile gives none.
const (
	hostWords = "a photo isn't on an accepted photo server"
	hashWords = "a photo's address isn't its hash"
	maxWords  = "too many photos"
)

// server is a made-up blob server's address, as a profile gives it.
const server = "https://blobs.example.org/"

// hash is a made-up photo's SHA-256, in lowercase hex.
const hash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"

// mediaURLs is a MediaURLs for listings' photos on server, at most three, named by their hashes.
func mediaURLs(t *testing.T) *listing.MediaURLs {
	t.Helper()
	r, err := listing.NewMediaURLs(listing.MediaURLsConfig{Kinds: []nostr.Kind{listingKind},
		Prefixes: []string{server}, Max: 3, HashInPath: true})
	if err != nil {
		t.Fatalf("got %v, want a rule", err)
	}
	return r
}

// photo is a photo as a listing gives it: an image tag and an imeta tag with the same URL.
func photo(url string) [][]string {
	return [][]string{{"image", url}, {"imeta", "url " + url, "m image/jpeg"}}
}

// photoNumbered is the address of the photo whose hash ends in digit.
func photoNumbered(digit string) string {
	return server + hash[:63] + digit
}

func TestMediaURLsTakesPhotosOnItsServers(t *testing.T) {
	r := mediaURLs(t)
	var three [][]string
	for _, digit := range []string{"1", "2", "3"} {
		three = append(three, photo(photoNumbered(digit))...)
	}
	tests := []struct {
		name string
		tags [][]string
	}{
		{"no photos", nil},
		{"one photo by its hash", photo(server + hash)},
		{"with an extension", photo(server + hash + ".jpg")},
		{"the most photos", three},
		{"one photo given twice", append(photo(server+hash), photo(server+hash)...)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if v, has := check(r, seeded(t, input(listingKind, test.tags...))); has {
				t.Errorf("got %v, want no objection", v)
			}
		})
	}
}

func TestMediaURLsTakesAPhotoByItsHashInAnyOfItsFolders(t *testing.T) {
	r, err := listing.NewMediaURLs(listing.MediaURLsConfig{Kinds: []nostr.Kind{listingKind},
		Prefixes: []string{server, server + "thumbs/"}, Max: 1, HashInPath: true})
	if err != nil {
		t.Fatal(err)
	}
	if v, has := check(r, seeded(t, input(listingKind, photo(server+"thumbs/"+hash)...))); has {
		t.Errorf("got %v, want no objection to a photo named by its hash in the folder of the second prefix", v)
	}
	if v, want := first(check(r, seeded(t, input(listingKind, photo(server+"other/"+hash)...)))),
		refusal(hashWords, "mediaurls.hash", "image"); v != want {
		t.Errorf("got %v, want %v: a folder no prefix names", v, want)
	}
}

func TestMediaURLsRefusesPhotosOffItsServers(t *testing.T) {
	var four [][]string
	for _, digit := range []string{"1", "2", "3", "4"} {
		four = append(four, photo(photoNumbered(digit))...)
	}
	tests := []struct {
		name  string
		tags  [][]string
		want  string // the rule, after "mediaurls."
		field string
	}{
		{"a foreign host", photo("https://elsewhere.example.net/" + hash), "host", "image"},
		{"a host that starts as the server's", photo("https://blobs.example.org.example.net/" + hash), "host",
			"image"},
		{"only the imeta foreign", [][]string{{"image", server + hash},
			{"imeta", "url https://elsewhere.example.net/" + hash}}, "host", "imeta"},
		{"not a URL", [][]string{{"image", "not a url"}}, "host", "image"},
		{"plain http", photo("http://blobs.example.org/" + hash), "host", "image"},
		{"uppercase hex", photo(server + strings.ToUpper(hash)), "hash", "image"},
		{"a query string", photo(server + hash + "?size=large"), "hash", "image"},
		{"a fragment", photo(server + hash + "#top"), "hash", "image"},
		{"a short hash", photo(server + hash[:62]), "hash", "image"},
		{"a folder", photo(server + "photos/" + hash), "hash", "image"},
		{"an extension in capitals", photo(server + hash + ".JPG"), "hash", "image"},
		{"an extension of nine letters", photo(server + hash + ".jpegimage"), "hash", "image"},
		{"one photo too many", four, "max", "image"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(mediaURLs(t), seeded(t, input(listingKind, test.tags...)))
			words := map[string]string{"host": hostWords, "hash": hashWords, "max": maxWords}[test.want]
			if want := refusal(words, "mediaurls."+test.want, test.field); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

// An address that starts with a prefix is in its folder only while a client, which resolves dot segments away and
// reads a backslash as a slash, keeps it there: a photo that leaves the folder is on no server the rule takes, as
// its url or as any other address its imeta gives.
func TestMediaURLsRefusesAnAddressThatLeavesItsFolder(t *testing.T) {
	photos := server + "photos/"
	tests := []struct {
		name    string
		address string
		hashes  bool   // whether the rule requires each address to be a hash
		want    string // the rule, after "mediaurls.", or empty for no objection
	}{
		{"a photo in the folder", photos + "a.jpg", false, ""},
		{"a photo in a folder inside it", photos + "2026/a.jpg", false, ""},
		{"a dot-dot segment", photos + "../private/a.jpg", false, "host"},
		{"a dot-dot segment in percents", photos + "%2e%2E/private/a.jpg", false, "host"},
		{"half a dot-dot segment in percents", photos + ".%2e/private/a.jpg", false, "host"},
		{"a dot segment", photos + "./a.jpg", false, "host"},
		{"a backslash, which a browser reads as a slash", photos + `..\private\a.jpg`, false, "host"},
		{"a dot-dot segment before a hash", photos + "../" + hash, true, "host"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r, err := listing.NewMediaURLs(listing.MediaURLsConfig{Kinds: []nostr.Kind{listingKind},
				Prefixes: []string{photos}, Max: 1, HashInPath: test.hashes})
			if err != nil {
				t.Fatal(err)
			}
			inFolder := photos + "b.jpg"
			if test.hashes {
				inFolder = photos + hash
			}
			for _, tags := range [][][]string{
				photo(test.address),
				{{"imeta", "url " + inFolder, "thumb " + test.address}},
			} {
				v, has := check(r, seeded(t, input(listingKind, tags...)))
				if test.want == "" {
					if has {
						t.Errorf("%v: got %v, want no objection", tags, v)
					}
					continue
				}
				if want := refusal(hostWords, "mediaurls."+test.want, tags[0][0]); !has || v != want {
					t.Errorf("%v: got %v (%v), want %v", tags, v, has, want)
				}
			}
		})
	}
}

func TestMediaURLsReadsOnlyItsKindsAndTags(t *testing.T) {
	if v, has := check(mediaURLs(t), seeded(t, input(1, photo("https://elsewhere.example.net/"+hash)...))); has {
		t.Errorf("got %v, want no opinion on a kind the rule doesn't read", v)
	}
	r, err := listing.NewMediaURLs(listing.MediaURLsConfig{ID: "photos", Kinds: []nostr.Kind{listingKind},
		Tags: []string{"image"}, Prefixes: []string{server}, Max: 1, Words: listing.MediaURLsWords{Max: "one photo"}})
	if err != nil {
		t.Fatal(err)
	}
	in := input(listingKind, []string{"image", server + hash}, []string{"imeta", "url https://elsewhere.example.net/x"})
	if v, has := check(r, seeded(t, in)); has {
		t.Errorf("got %v, want no objection to a tag the rule doesn't read, nor a path with no hash", v)
	}
	in = input(listingKind, []string{"image", server + hash}, []string{"image", server + "other"})
	if v, want := first(check(r, seeded(t, in))), refusal("one photo", "photos.max", "image"); v != want {
		t.Errorf("got %v, want %v", v, want)
	}
}

func TestMediaURLsChecksEveryAddressOfAPhoto(t *testing.T) {
	foreign := "https://elsewhere.example.net/" + hash
	thumb := server + strings.Repeat("1", 64) + ".jpg"
	tests := []struct {
		name   string
		hashes bool     // whether the rule requires each address to be a hash
		imeta  []string // the photo's imeta fields, after its url
		want   string   // the rule, after "mediaurls.", or empty for no objection
	}{
		{"its other addresses on the server", true, []string{"x " + hash, "thumb " + thumb,
			"image " + photoNumbered("2"), "fallback " + server + hash + ".jpg"}, ""},
		{"a foreign fallback", true, []string{"fallback " + foreign}, "host"},
		{"a foreign thumb", true, []string{"thumb " + foreign}, "host"},
		{"a foreign preview", true, []string{"image " + foreign}, "host"},
		{"a foreign fallback with no hashes required", false, []string{"fallback " + foreign}, "host"},
		{"a thumb not named by a hash", true, []string{"thumb " + server + "thumb.jpg"}, "hash"},
		{"an x that isn't the url's hash", true, []string{"x " + strings.Repeat("0", 64)}, "hash"},
		{"an x in capitals", true, []string{"x " + strings.ToUpper(hash)}, "hash"},
		{"an x with no hashes required", false, []string{"x " + strings.Repeat("0", 64)}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r, err := listing.NewMediaURLs(listing.MediaURLsConfig{Kinds: []nostr.Kind{listingKind},
				Prefixes: []string{server}, Max: 1, HashInPath: test.hashes})
			if err != nil {
				t.Fatal(err)
			}
			imeta := append([]string{"imeta", "url " + server + hash}, test.imeta...)
			v, has := check(r, seeded(t, input(listingKind, []string{"image", server + hash}, imeta)))
			if test.want == "" {
				if has {
					t.Errorf("got %v, want no objection: a photo's other addresses are the same photo", v)
				}
				return
			}
			words := map[string]string{"host": hostWords, "hash": hashWords}[test.want]
			if want := refusal(words, "mediaurls."+test.want, "imeta"); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

func TestMediaURLsChecksItsTagBesideAMalformedTagOfTheOther(t *testing.T) {
	foreign := "https://elsewhere.example.net/" + hash
	tests := []struct {
		tag  string // the one tag the rule reads
		tags [][]string
	}{
		{"image", [][]string{{"image", foreign}, {"imeta", "x"}}},
		{"imeta", [][]string{{"imeta", "url " + foreign}, {"image", "not a url"}}},
	}
	for _, test := range tests {
		t.Run(test.tag, func(t *testing.T) {
			r, err := listing.NewMediaURLs(listing.MediaURLsConfig{Kinds: []nostr.Kind{listingKind},
				Tags: []string{test.tag}, Prefixes: []string{server}, Max: 3, HashInPath: true})
			if err != nil {
				t.Fatal(err)
			}
			v, has := check(r, seeded(t, input(listingKind, test.tags...)))
			if want := refusal(hostWords, "mediaurls.host", test.tag); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

func TestNewMediaURLsRefusesWhatItCantRun(t *testing.T) {
	kinds := []nostr.Kind{listingKind}
	tests := []struct {
		name   string
		config listing.MediaURLsConfig
		want   strict.Errors
	}{
		{"nothing", listing.MediaURLsConfig{}, strict.Errors{{Path: "$.kinds", Problem: listing.NoKinds},
			{Path: "$.prefixes", Problem: listing.NoPrefixes}, {Path: "$.max", Problem: listing.BadMax}}},
		{"a tag that holds no photo", listing.MediaURLsConfig{Kinds: kinds, Tags: []string{"image", "thumb"},
			Prefixes: []string{server}, Max: 1}, strict.Errors{{Path: "$.tags[1]", Problem: listing.BadTag}}},
		{"a tag twice", listing.MediaURLsConfig{Kinds: kinds, Tags: []string{"image", "image"},
			Prefixes: []string{server}, Max: 1}, strict.Errors{{Path: "$.tags[1]", Problem: listing.BadTag}}},
		{"a prefix with no slash at its end", listing.MediaURLsConfig{Kinds: kinds,
			Prefixes: []string{"https://blobs.example.org"}, Max: 1},
			strict.Errors{{Path: "$.prefixes[0]", Problem: listing.BadPrefix}}},
		{"a prefix with a query", listing.MediaURLsConfig{Kinds: kinds,
			Prefixes: []string{server, "https://blobs.example.org/?a=/"}, Max: 1},
			strict.Errors{{Path: "$.prefixes[1]", Problem: listing.BadPrefix}}},
		{"a prefix with no host", listing.MediaURLsConfig{Kinds: kinds, Prefixes: []string{"https:///"}, Max: 1},
			strict.Errors{{Path: "$.prefixes[0]", Problem: listing.BadPrefix}}},
		{"a prefix on ftp", listing.MediaURLsConfig{Kinds: kinds, Prefixes: []string{"ftp://blobs.example.org/"},
			Max: 1}, strict.Errors{{Path: "$.prefixes[0]", Problem: listing.BadPrefix}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := listing.NewMediaURLs(test.config)
			if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
