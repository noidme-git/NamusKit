package webfolder_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/webfolder"
)

// The made-up folders the tests name: a server's root, and a folder on it.
const (
	root   = "https://blobs.example.org/"
	photos = root + "photos/"
)

func TestParse(t *testing.T) {
	tests := []struct {
		name   string
		prefix string
		scheme string // empty when it isn't a folder
	}{
		{"a server's root", root, "https"},
		{"a folder on it", photos, "https"},
		{"plain http and a port", "http://blobs.example.org:8080/photos/", "http"},
		{"another scheme, in capitals", "S3://bucket.example.org/", "s3"},
		{"no slash at its end", "https://blobs.example.org/photos", ""},
		{"a query", "https://blobs.example.org/?a=/", ""},
		{"a fragment", "https://blobs.example.org/#/", ""},
		{"no host", "https:///", ""},
		{"a user", "https://someone@blobs.example.org/", ""},
		{"no scheme", "//blobs.example.org/", ""},
		{"a path alone", "/photos/", ""},
		{"opaque", "mailto:someone/", ""},
		{"a dot-dot segment", root + "photos/../", ""},
		{"a dot segment in percents", root + "%2E/", ""},
		{"a backslash", root + `photos\`, ""},
		{"a space", root + "my photos/", ""},
		{"a broken percent", root + "%zz/", ""},
		{"a control character", root + "\x7f/", ""},
		{"nothing", "", ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder, isFolder := webfolder.Parse(test.prefix)
			switch {
			case test.scheme == "" && (isFolder || folder != webfolder.Folder{}):
				t.Errorf("took %q as %q", test.prefix, folder)
			case test.scheme != "" && (!isFolder || folder.String() != test.prefix || folder.Scheme() != test.scheme):
				t.Errorf("read %q as %q, %q, %v; want it as it is, %q, true", test.prefix, folder, folder.Scheme(),
					isFolder, test.scheme)
			}
		})
	}
}

// holdsTests are addresses a folder holds or not, as a client that follows WHATWG's URL standard resolves them.
var holdsTests = []struct {
	name    string
	folder  string
	address string
	want    bool
}{
	{"a file in the folder", photos, photos + "a.jpg", true},
	{"a file in a folder inside it", photos, photos + "2026/a.jpg", true},
	{"the folder itself", photos, photos, true},
	{"a query and a fragment", photos, photos + "a.jpg?size=2#top", true},
	{"two dots inside a name", photos, photos + "a..jpg", true},
	{"three dots", photos, photos + ".../a.jpg", true},
	{"a percent that's no dot", photos, photos + "a%20b.jpg", true},
	{"a folder inside the root", root, photos + "a.jpg", true},
	{"the folder's parent", photos, root + "a.jpg", false},
	{"another server", photos, "https://elsewhere.example.net/photos/a.jpg", false},
	{"a server whose name starts as the folder's", root, "https://blobs.example.org.example.net/a.jpg", false},
	{"another scheme", photos, "http://blobs.example.org/photos/a.jpg", false},
	{"a dot-dot segment", photos, photos + "../private/a.jpg", false},
	{"a dot-dot segment at the end", photos, photos + "..", false},
	{"a dot-dot segment in percents", photos, photos + "%2e%2E/private/a.jpg", false},
	{"half a dot-dot segment in percents", photos, photos + ".%2e/private/a.jpg", false},
	{"the other half", photos, photos + "%2E./private/a.jpg", false},
	{"a dot segment", photos, photos + "./a.jpg", false},
	{"a dot segment in percents", photos, photos + "%2e/a.jpg", false},
	{"a slash in percents before a dot-dot segment", photos, photos + "a%2f..%2fb.jpg", false},
	{"a backslash, which a browser reads as a slash", photos, photos + `..\private\a.jpg`, false},
	{"a space at the end, which a browser drops", photos, photos + ".. ", false},
	{"a tab, which a browser drops", photos, photos + ".\t./a.jpg", false},
	{"a newline, which a browser drops", photos, photos + ".\n./a.jpg", false},
	{"a broken percent", photos, photos + "%zz.jpg", false},
	{"a dot-dot segment in the root", root, root + "../a.jpg", false},
	{"the zero folder", "", photos + "a.jpg", false},
	{"no folder", "photos/", "photos/a.jpg", false},
}

func TestHolds(t *testing.T) {
	for _, test := range holdsTests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzHolds", []byte(test.address))
			folder, _ := webfolder.Parse(test.folder)
			if got := folder.Holds(test.address); got != test.want {
				t.Errorf("%q holds %q: got %v, want %v", test.folder, test.address, got, test.want)
			}
		})
	}
}
