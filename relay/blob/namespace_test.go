package blob_test

import (
	"bytes"
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// profile is what a server keeps for each of its namespaces: here, its rules and one quota.
type profile struct {
	Rules      blob.Rules `json:"rules"`
	DailyBytes int64      `json:"dailyBytes"`
}

// twoApps is a server shared by two apps: one keeps photos, the other sealed files.
func twoApps() []blob.Namespace[profile] {
	return []blob.Namespace[profile]{
		{Name: "photos", Hosts: []string{"images.example.org"}, Store: "/srv/blobs/photos",
			Profile: profile{Rules: jpegOnly(), DailyBytes: 50 << 20}},
		{Name: "transit", Hosts: []string{"transit.example.org", "kit.example.net"}, Store: "/srv/blobs/transit",
			Profile: profile{Rules: sealedOnly(), DailyBytes: 500 << 20}},
	}
}

func TestNamespacesPick(t *testing.T) {
	namespaces, err := blob.NewNamespaces(twoApps())
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		host string
		want string
	}{
		{"images.example.org", "photos"},
		{"images.example.org:443", "photos"},
		{"Images.Example.ORG", "photos"},
		{"images.example.org.", "photos"},
		{"transit.example.org", "transit"},
		{"kit.example.net:8443", "transit"},
		{"\u212ait.example.net", ""},
		{"other.example.org", ""},
		{"x.images.example.org", ""},
		{"example.org", ""},
		{"images.example.org:https", ""},
		{"images.example.org:", ""},
		{"[2001:db8::1]:443", ""},
		{"192.0.2.1", ""},
		{"images.example.orgK", ""},
		{"", ""},
	}
	for _, tc := range tests {
		t.Run(tc.host, func(t *testing.T) {
			got, err := namespaces.Pick(tc.host)
			if tc.want == "" {
				if !errors.Is(err, blob.UnknownHost) {
					t.Fatalf("Pick = %q, %v; want UnknownHost", got.Name, err)
				}
				return
			}
			if err != nil || got.Name != tc.want {
				t.Fatalf("Pick = %q, %v; want %q", got.Name, err, tc.want)
			}
		})
	}
}

func TestNamespacesKeepTheirOwn(t *testing.T) {
	namespaces, err := blob.NewNamespaces(twoApps())
	if err != nil {
		t.Fatal(err)
	}
	photos, _ := namespaces.Pick("images.example.org")
	transit, _ := namespaces.Pick("transit.example.org")
	if photos.Store != "/srv/blobs/photos" || photos.Profile.DailyBytes != 50<<20 {
		t.Fatalf("photos = %+v", photos)
	}
	if transit.Store != "/srv/blobs/transit" || transit.Profile.DailyBytes != 500<<20 {
		t.Fatalf("transit = %+v", transit)
	}
	photo, sealedBytes := jpegOf(t, 8, 8), sealed(t, 64)
	testkit.CheckSeeds(t, "FuzzAccept", photo, sealedBytes)
	if _, err := transit.Profile.Rules.Accept(bytes.NewReader(photo)); err != nil {
		t.Fatalf("transit's rules refused sealed bytes: %v", err)
	}
	if _, err := photos.Profile.Rules.Accept(bytes.NewReader(sealedBytes)); !errors.Is(err, blob.WrongType) {
		t.Fatalf("photos' rules took sealed bytes: %v", err)
	}
}

func TestNewNamespacesRefuses(t *testing.T) {
	tests := []struct {
		name   string
		change func([]blob.Namespace[profile]) []blob.Namespace[profile]
		want   strict.Errors
	}{
		{"none", func([]blob.Namespace[profile]) []blob.Namespace[profile] { return nil },
			strict.Errors{{Path: "$", Problem: blob.NoNamespaces}}},
		{"a name twice", func(n []blob.Namespace[profile]) []blob.Namespace[profile] { n[1].Name = "photos"; return n },
			strict.Errors{{Path: "$[1].name", Problem: blob.NameTwice}}},
		{"a name in capitals", func(n []blob.Namespace[profile]) []blob.Namespace[profile] { n[0].Name = "Photos"; return n },
			strict.Errors{{Path: "$[0].name", Problem: config.BadAppName}}},
		{"no name", func(n []blob.Namespace[profile]) []blob.Namespace[profile] { n[0].Name = ""; return n },
			strict.Errors{{Path: "$[0].name", Problem: config.BadAppName}}},
		{"no hosts", func(n []blob.Namespace[profile]) []blob.Namespace[profile] { n[0].Hosts = nil; return n },
			strict.Errors{{Path: "$[0].hosts", Problem: blob.NoHosts}}},
		{"a host in two namespaces", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[1].Hosts = append(n[1].Hosts, "images.example.org")
			return n
		}, strict.Errors{{Path: "$[1].hosts[2]", Problem: blob.HostTwice}}},
		{"a host in capitals", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Hosts = []string{"Images.example.org"}
			return n
		}, strict.Errors{{Path: "$[0].hosts[0]", Problem: blob.BadHost}}},
		{"a host with a port", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Hosts = []string{"images.example.org:443"}
			return n
		}, strict.Errors{{Path: "$[0].hosts[0]", Problem: blob.BadHost}}},
		{"a wildcard", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Hosts = []string{"*.example.org"}
			return n
		}, strict.Errors{{Path: "$[0].hosts[0]", Problem: blob.BadHost}}},
		{"an address", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Hosts = []string{"192.0.2.1"}
			return n
		}, strict.Errors{{Path: "$[0].hosts[0]", Problem: blob.BadHost}}},
		{"a label that starts with a hyphen", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Hosts = []string{"-images.example.org"}
			return n
		}, strict.Errors{{Path: "$[0].hosts[0]", Problem: blob.BadHost}}},
		{"a relative store", func(n []blob.Namespace[profile]) []blob.Namespace[profile] { n[0].Store = "blobs"; return n },
			strict.Errors{{Path: "$[0].store", Problem: blob.BadStore}}},
		{"a store that isn't clean", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Store = "/srv/blobs/transit/../photos"
			return n
		}, strict.Errors{{Path: "$[0].store", Problem: blob.BadStore}}},
		{"a store with a control character", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[0].Store = "/srv/blobs/photos\n"
			return n
		}, strict.Errors{{Path: "$[0].store", Problem: blob.BadStore}}},
		{"one store for two", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[1].Store = "/srv/blobs/photos"
			return n
		}, strict.Errors{{Path: "$[1].store", Problem: blob.StoreShared}}},
		{"a store inside another", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[1].Store = "/srv/blobs/photos/transit"
			return n
		}, strict.Errors{{Path: "$[1].store", Problem: blob.StoreShared}}},
		{"a store that holds another", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[1].Store = "/srv/blobs"
			return n
		}, strict.Errors{{Path: "$[1].store", Problem: blob.StoreShared}}},
		{"the root, beside another store", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n[1].Store = "/"
			return n
		}, strict.Errors{{Path: "$[1].store", Problem: blob.BadStore}}},
		{"the root, as the only store", func(n []blob.Namespace[profile]) []blob.Namespace[profile] {
			n = n[:1]
			n[0].Store = "/"
			return n
		}, strict.Errors{{Path: "$[0].store", Problem: blob.BadStore}}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := blob.NewNamespaces(tc.change(twoApps()))
			var got strict.Errors
			if !errors.As(err, &got) || !equalErrors(got, tc.want) {
				t.Fatalf("NewNamespaces = %v; want %v", err, tc.want)
			}
		})
	}
}

func TestNamespacesFromAnInstanceFile(t *testing.T) {
	const file = `[{"name":"photos","hosts":["images.example.org"],"store":"/srv/blobs/photos",` +
		`"profile":{"rules":{"types":["image/jpeg"],"maxBytes":2097152,"maxPixels":16777216,"maxSide":4096},` +
		`"dailyBytes":52428800}}]`
	var list []blob.Namespace[profile]
	if err := strict.Decode([]byte(file), &list); err != nil {
		t.Fatal(err)
	}
	namespaces, err := blob.NewNamespaces(list)
	if err != nil {
		t.Fatal(err)
	}
	got, err := namespaces.Pick("images.example.org")
	if err != nil || got.Profile.Rules.MaxSide != 4096 || got.Profile.Rules.Validate() != nil {
		t.Fatalf("Pick = %+v, %v", got, err)
	}
	var zero blob.Namespaces[profile]
	if _, err := zero.Pick("images.example.org"); !errors.Is(err, blob.UnknownHost) {
		t.Fatalf("the zero Namespaces picked %v", err)
	}
}
