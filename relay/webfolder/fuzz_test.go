package webfolder_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/webfolder"
)

// origin is the scheme and host of the folders the fuzz test reads addresses in.
const origin = "https://blobs.example.org"

// FuzzHolds reads any text as an address, alone and after each of a server's root and a folder on it, and holds Holds
// to the package's promise, apart from the code: an address a folder holds stays in it as a client that follows
// WHATWG's URL standard resolves it (clientPath), and is held by every folder that holds that folder; and an address
// that is the folder and then only letters, digits, "-", "_" and slashes is always held. Its seeds hold every
// address the unit table reads.
func FuzzHolds(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(),
		[]byte(photos+"%2E%2e/a.jpg"),
		[]byte(photos+"..\x00"),
		[]byte(photos+"a/..%20"),
		[]byte(photos+" .."),
		[]byte(photos+"..?/photos/"),
		[]byte(photos+"..#/photos/"),
		[]byte(photos+"\r..\n/"),
	)
	folders := []string{root, photos}
	f.Fuzz(func(t *testing.T, text []byte) {
		for _, prefix := range folders {
			folder, isFolder := webfolder.Parse(prefix)
			if !isFolder {
				t.Fatalf("%q isn't a folder", prefix)
			}
			for _, address := range []string{string(text), prefix + string(text)} {
				if folder.Holds(address) {
					checkStays(t, prefix, address)
				}
			}
			if plain := prefix + plainPath(text); !folder.Holds(plain) {
				t.Errorf("%q doesn't hold %q, which has nothing a client resolves", prefix, plain)
			}
		}
	})
}

// checkStays fails t unless address, which the folder prefix holds, stays in it as a client resolves it, and the
// server's root, which holds the folder, holds it too.
func checkStays(t *testing.T, prefix, address string) {
	t.Helper()
	path, isOn := clientPath(address)
	if folderPath := strings.TrimPrefix(prefix, origin); !isOn || !strings.HasPrefix(path, folderPath) {
		t.Errorf("%q holds %q, which a client resolves to %q, %v: out of the folder", prefix, address, path, isOn)
	}
	if rootFolder, _ := webfolder.Parse(root); !rootFolder.Holds(address) {
		t.Errorf("%q holds %q, but the server's root, which holds the folder, doesn't", prefix, address)
	}
}

// clientPath is the path a client that follows WHATWG's URL standard resolves address to, when it's on origin's
// server: the address with every C0 control and space at either end dropped and every tab and newline removed, then
// its path, up to a "?" or a "#", with each backslash read as a slash, as for an http or https URL, and its dot
// segments resolved away: "." and ".." with any dot written as "%2e", in either case. A dot segment at the end leaves
// an empty one, as the standard does. False for an address that, so read, isn't on origin's server.
func clientPath(address string) (string, bool) {
	address = strings.TrimFunc(address, func(r rune) bool { return r <= ' ' })
	address = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(address)
	rest, isOn := strings.CutPrefix(address, origin)
	if !isOn {
		return "", false
	}
	if end := strings.IndexAny(rest, "?#"); end >= 0 {
		rest = rest[:end]
	}
	rest = strings.ReplaceAll(rest, `\`, "/")
	if !strings.HasPrefix(rest, "/") {
		return "", false
	}
	segments := strings.Split(rest[1:], "/")
	var path []string
	for index, segment := range segments {
		isLast := index == len(segments)-1
		switch strings.ToLower(segment) {
		case "..", ".%2e", "%2e.", "%2e%2e":
			path = path[:max(len(path)-1, 0)]
		case ".", "%2e":
		default:
			path = append(path, segment)
			continue
		}
		if isLast {
			path = append(path, "")
		}
	}
	return "/" + strings.Join(path, "/"), true
}

// plainPath is text written in letters, digits, "-", "_" and slashes alone, one for each byte: a path with nothing a
// client resolves.
func plainPath(text []byte) string {
	const alphabet = "abcdefghijklmnopqrstuvwxyz0123456789-_/"
	written := make([]byte, len(text))
	for index, b := range text {
		written[index] = alphabet[int(b)%len(alphabet)]
	}
	return string(written)
}
