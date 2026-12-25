package main

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// writeSeeded writes text to path, as writeFile does, and checks that the seeds of the fuzz test named fuzz hold the
// file it wrote.
func writeSeeded(t *testing.T, fuzz, path, text string) {
	t.Helper()
	writeFile(t, path, text)
	testkit.CheckSeeds(t, fuzz, []byte(strings.TrimSpace(text)+"\n"))
}

// FuzzReadConfig reads any file, with the keys testkit.PlantKeys plants in it, as the server's configuration, and holds
// readConfig to what it promises: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal); the
// same result on every reading; and a configuration it takes, of this server's version, with an address to listen on,
// a proxy only with its header, and namespaces that each name every file they share, the profile at an absolute path,
// hosts no other namespace has, a store at an absolute path, and a relay read one way: through its scan, the binary
// at an absolute path, or over its socket alone. Its seeds hold every configuration a unit table reads.
func FuzzReadConfig(f *testing.F) {
	path := filepath.Join(f.TempDir(), "blob-server.json")
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v": 1, "listen": ":8080", "namespaces": [{"name": "photos", `+
		`"hosts": ["`+host+`"], "store": "/srv/blobs/photos"}]}`+"\n"))
	f.Fuzz(func(t *testing.T, file []byte) {
		if err := os.WriteFile(path, testkit.PlantKeys(file), 0o600); err != nil {
			t.Fatal(err)
		}
		c, err := readConfig(path)
		testkit.CheckRefusal(t, err)
		again, errAgain := readConfig(path)
		if !reflect.DeepEqual(again, c) || !sameError(errAgain, err) {
			t.Fatalf("read once as %+v, %v; then as %+v, %v", c, err, again, errAgain)
		}
		if err != nil {
			return
		}
		if c.V != configVersion || c.Listen == "" || c.Proxy != nil && c.Proxy.Header == "" || len(c.Namespaces) == 0 {
			t.Errorf("took the configuration %+v", c)
		}
		hosts := map[string]bool{}
		for _, space := range c.Namespaces {
			checkNamespace(t, space, hosts)
		}
	})
}

// checkNamespace checks a namespace a configuration took: every file it shares named, its profile at an absolute
// path, hosts not in hosts, which it adds them to, its store at an absolute path, and its relay read one way.
func checkNamespace(t *testing.T, space namespaceConfig, hosts map[string]bool) {
	t.Helper()
	if space.Profile == "" || space.Bans == "" || space.Drafts == "" || space.Control == "" ||
		!filepath.IsAbs(space.Profile) || !filepath.IsAbs(space.Store) || len(space.Hosts) == 0 {
		t.Errorf("took the namespace %+v", space)
	}
	for _, name := range space.Hosts {
		if hosts[name] {
			t.Errorf("took the host %q twice", name)
		}
		hosts[name] = true
	}
	if relay := space.Relay; relay != nil && (relay.URL == "" || relay.MaxMessage == 0 ||
		relay.SocketOnly == (len(relay.Scan) > 0) || len(relay.Scan) > 0 && !filepath.IsAbs(relay.Scan[0])) {
		t.Errorf("took the relay %+v", relay)
	}
}

// FuzzReadProfile reads any file, with the keys testkit.PlantKeys plants in it, as a namespace's profile, and holds
// readProfile to what it promises: a refusal within strict's bounds that repeats no key; the same result on every
// reading; and a profile it takes, of this server's version, whose uploaders are "any" or "relayKnown", with known
// keys only for relayKnown and no bound on them below zero, and a report pace only where it takes reports, each
// network's a token bucket or the server's. Its seeds hold the templates and every profile a unit table reads.
func FuzzReadProfile(f *testing.F) {
	path := filepath.Join(f.TempDir(), "profile.json")
	for _, template := range []string{publicImagesTemplate, sealedTransitTemplate} {
		data, err := os.ReadFile(template)
		if err != nil {
			f.Fatal(err)
		}
		testkit.CheckSeeds(f, f.Name(), data)
	}
	f.Fuzz(func(t *testing.T, file []byte) {
		if err := os.WriteFile(path, testkit.PlantKeys(file), 0o600); err != nil {
			t.Fatal(err)
		}
		p, err := readProfile(path)
		testkit.CheckRefusal(t, err)
		again, errAgain := readProfile(path)
		if !reflect.DeepEqual(again, p) || !sameError(errAgain, err) {
			t.Fatalf("read once as %+v, %v; then as %+v, %v", p, err, again, errAgain)
		}
		if err != nil {
			return
		}
		if p.V != profileVersion || p.Uploaders != uploadersAnyone && p.Uploaders != uploadersRelayKnown ||
			p.Uploaders != uploadersRelayKnown && p.Known.given() || p.Known.MaxKeys < 0 {
			t.Errorf("took the uploaders %q, knowing %+v", p.Uploaders, p.Known)
		}
		if !p.Reports && p.ReportPace != (reportPaceProfile{}) {
			t.Errorf("took a report pace where the namespace takes no reports: %+v", p.ReportPace)
		}
		for _, pace := range []paceProfile{p.ReportPace.Net64, p.ReportPace.Net48} {
			if pace != (paceProfile{}) && (pace.Burst < 1 || pace.Every <= 0) {
				t.Errorf("took the pace %+v", pace)
			}
		}
	})
}

// sameError reports whether a and b are both nil, or say the same.
func sameError(a, b error) bool {
	return a == nil && b == nil || a != nil && b != nil && a.Error() == b.Error()
}
