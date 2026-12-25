package blob

import (
	"path"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// What NewNamespaces refuses a list of namespaces with. Each says what the value must be, never what it was.
const (
	// NoNamespaces is a list with no namespace in it.
	NoNamespaces strict.Problem = "no namespaces"
	// BadName is text that isn't a namespace's name.
	BadName strict.Problem = "not a name: a lowercase letter, then up to 31 lowercase letters, digits and -"
	// NameTwice is a name an earlier namespace has.
	NameTwice strict.Problem = "a name given twice"
	// NoHosts is a namespace with no host to answer on.
	NoHosts strict.Problem = "no hosts"
	// BadHost is text that isn't a hostname as a namespace gives one: lowercase DNS labels, with no port, final dot
	// or wildcard, and no address.
	BadHost strict.Problem = "not a hostname: lowercase letters, digits and -, in labels between dots"
	// HostTwice is a host given already, by this namespace or another.
	HostTwice strict.Problem = "a host given twice"
	// BadStore is text that isn't a store root: an absolute path, written clean, other than the root.
	BadStore strict.Problem = "not a store root: an absolute path with no . or .. and no slash at its end"
	// StoreShared is a store root an earlier namespace's is, or is inside, or holds.
	StoreShared strict.Problem = "a store root another namespace's is, holds or is inside"
)

// Namespace is one app's part of a blob server that several apps share: its name, the hostnames it answers on, the
// folder its blobs are kept under, and its profile. P is the profile's type, which the server that composes the
// parts defines: the namespace's rules, its quotas, and whatever else it keeps apart from the other namespaces.
type Namespace[P any] struct {
	// Name names the namespace in counts and logs: a lowercase letter, then up to 31 lowercase letters, digits
	// and "-".
	Name string `json:"name"`
	// Hosts are the hostnames the namespace answers on, in lower case: a Blossom client builds a blob's URL from
	// the server's, so a namespace has hosts of its own rather than a path.
	Hosts []string `json:"hosts"`
	// Store is the root of the folders its blobs are kept in: an absolute path that no other namespace's store
	// root is, holds or is inside, so two apps' blobs never mix.
	Store string `json:"store"`
	// Profile is the namespace's own profile.
	Profile P `json:"profile"`
}

// Namespaces is one server for several apps: a request's host picks the namespace it goes to. The zero Namespaces
// picks none.
type Namespaces[P any] struct {
	byHost map[string]Namespace[P]
}

// NewNamespaces checks a list of namespaces, and makes the Namespaces that picks among them. Its error is a
// strict.Errors, with paths into the list as a JSON document: a bad or repeated name, a namespace without hosts, a
// bad host or one given twice, and a bad store root or one that overlaps another's; at once, within the bounds a
// strict.Collector keeps, so it checks no further once they're full.
func NewNamespaces[P any](list []Namespace[P]) (Namespaces[P], error) {
	var refusals strict.Collector
	if len(list) == 0 {
		refusals.Refuse("$", NoNamespaces)
	}
	byHost := map[string]Namespace[P]{}
	for index, space := range list {
		if refusals.IsFull() {
			break
		}
		at := "$[" + strconv.Itoa(index) + "]"
		earlier := list[:index]
		switch {
		case !isName(space.Name):
			refusals.Refuse(at+".name", BadName)
		case slices.ContainsFunc(earlier, func(other Namespace[P]) bool { return other.Name == space.Name }):
			refusals.Refuse(at+".name", NameTwice)
		}
		if len(space.Hosts) == 0 {
			refusals.Refuse(at+".hosts", NoHosts)
		}
		for number, host := range space.Hosts {
			if refusals.IsFull() {
				break
			}
			hostAt := at + ".hosts[" + strconv.Itoa(number) + "]"
			if _, given := byHost[host]; given {
				refusals.Refuse(hostAt, HostTwice)
			} else if !isHostname(host) {
				refusals.Refuse(hostAt, BadHost)
			} else {
				byHost[host] = space
			}
		}
		switch {
		case !isStoreRoot(space.Store):
			refusals.Refuse(at+".store", BadStore)
		case slices.ContainsFunc(earlier, func(other Namespace[P]) bool {
			return isStoreRoot(other.Store) && overlaps(other.Store, space.Store)
		}):
			refusals.Refuse(at+".store", StoreShared)
		}
	}
	if err := refusals.Err(); err != nil {
		return Namespaces[P]{}, err
	}
	return Namespaces[P]{byHost: byHost}, nil
}

// Pick finds the namespace a request's host names, as the request gives it: with or without a port and a final
// dot, in any case of ASCII letters. It refuses a host no namespace answers on with UnknownHost.
func (n Namespaces[P]) Pick(host string) (Namespace[P], error) {
	if space, found := n.byHost[requestHost(host)]; found {
		return space, nil
	}
	return Namespace[P]{}, UnknownHost
}

// requestHost is a request's host as a namespace gives it: without its port and final dot, with its ASCII letters
// in lower case. It's "" for a host with a port that isn't a number.
func requestHost(host string) string {
	if at := strings.LastIndexByte(host, ':'); at >= 0 {
		if port := host[at+1:]; port == "" || strings.Trim(port, "0123456789") != "" {
			return ""
		}
		host = host[:at]
	}
	lower := []byte(strings.TrimSuffix(host, "."))
	for index, c := range lower {
		if c >= 'A' && c <= 'Z' {
			lower[index] = c + 'a' - 'A'
		}
	}
	return string(lower)
}

// isName reports whether text is a namespace's name.
func isName(text string) bool {
	if len(text) == 0 || len(text) > 32 || text[0] < 'a' || text[0] > 'z' {
		return false
	}
	for _, c := range []byte(text) {
		if (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-' {
			return false
		}
	}
	return true
}

// isHostname reports whether text is a hostname as a namespace gives one: up to 253 characters of DNS labels
// between dots, each 1 to 63 lowercase letters, digits and hyphens that neither starts nor ends with a hyphen, and
// a last label that isn't all digits, as an address's is.
func isHostname(text string) bool {
	if len(text) == 0 || len(text) > 253 {
		return false
	}
	labels := strings.Split(text, ".")
	for _, label := range labels {
		if len(label) == 0 || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range []byte(label) {
			if (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-' {
				return false
			}
		}
	}
	return strings.Trim(labels[len(labels)-1], "0123456789") != ""
}

// isStoreRoot reports whether text is a store root: an absolute path, written clean, below the filesystem's root,
// which would hold every folder the server can write.
func isStoreRoot(text string) bool {
	return path.IsAbs(text) && path.Clean(text) == text && text != "/"
}

// overlaps reports whether two store roots are one folder, or one holds the other.
func overlaps(a, b string) bool {
	return holds(a, b) || holds(b, a)
}

// holds reports whether the store root outer is the store root inner, or holds it.
func holds(outer, inner string) bool {
	return inner == outer || strings.HasPrefix(inner, outer+"/")
}
