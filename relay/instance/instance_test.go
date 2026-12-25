package instance_test

import (
	"errors"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// minimal is the smallest instance file the format takes: a name, a host, a hostname, one module and a secret.
const minimal = `{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org"],
 "modules":[{"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"}],
 "secrets":{"tls":"/etc/relay/secrets/tls.key"}}`

// edited is the minimal instance with one piece of its text replaced.
func edited(t *testing.T, from, to string) string {
	t.Helper()
	if !strings.Contains(minimal, from) {
		t.Fatalf("the minimal instance has no %q", from)
	}
	return strings.Replace(minimal, from, to, 1)
}

// checkRefusals checks that err refuses the instance with exactly want, or is nil when want is empty.
func checkRefusals(t *testing.T, err error, want strict.Errors) {
	t.Helper()
	if len(want) == 0 {
		if err != nil {
			t.Fatalf("refused: %v", err)
		}
		return
	}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Fatalf("got %v, want %v", err, want)
	}
}

func TestParseReadsTheInstance(t *testing.T) {
	got, err := instance.Parse([]byte(minimal))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	if got.Name != "sample" || got.Host.Region != "region-1" || !slices.Equal(got.Hostnames, []string{"relay.example.org"}) {
		t.Fatalf("read %+v", got)
	}
	if len(got.Modules) != 1 || got.Modules[0].Module != instance.Policy || got.Modules[0].Profile != "profiles/policy.json" {
		t.Fatalf("read modules %+v", got.Modules)
	}
}

func TestSecretPaths(t *testing.T) {
	hexKey := strings.Repeat("ab", 32)
	tests := []struct {
		name, path string
		want       strict.Errors
	}{
		{"an absolute, clean path", "/etc/relay/secrets/tls.key", nil},
		{"a raw key", hexKey, strict.Errors{{Path: "$.secrets.tls", Problem: config.InlineKey}}},
		{"a key in a path", "/etc/relay/" + hexKey, strict.Errors{{Path: "$.secrets.tls", Problem: config.InlineKey}}},
		{"a password", "correct horse battery staple", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
		{"a relative path", "secrets/tls.key", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
		{"a path that climbs", "/etc/relay/../tls.key", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
		{"a trailing slash", "/etc/relay/secrets/", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
		{"the root", "/", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
		{"a line break", "/etc/relay/tls\n.key", strict.Errors{{Path: "$.secrets.tls", Problem: instance.BadSecretPath}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			doc := edited(t, `"/etc/relay/secrets/tls.key"`, quoted(test.path))
			got, err := instance.Parse([]byte(doc))
			checkRefusals(t, err, test.want)
			if err == nil && got.Secrets["tls"] != instance.SecretPath(test.path) {
				t.Fatalf("read %q", got.Secrets["tls"])
			}
		})
	}
}

// However many rules an instance file breaks, its refusals keep strict's bounds: MaximumRefusals of them, and then
// TooManyRefusals at the place of the next.
func TestParseRefusalsKeepStrictsBounds(t *testing.T) {
	hostnames := strings.Repeat(`"Relay.example.org",`, 999) + `"Relay.example.org"`
	_, err := instance.Parse([]byte(edited(t, `["relay.example.org"]`, "["+hostnames+"]")))
	var want strict.Errors
	for index := range strict.MaximumRefusals {
		want = append(want, strict.Error{Path: "$.hostnames[" + strconv.Itoa(index) + "]", Problem: instance.BadHostname})
	}
	want = append(want, strict.Error{Path: "$.hostnames[16]", Problem: strict.TooManyRefusals})
	checkRefusals(t, err, want)
}

func TestScopeResolvesTheInstanceSecrets(t *testing.T) {
	got, err := instance.Parse([]byte(minimal))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	var tls config.Secret
	if err := tls.UnmarshalText([]byte("#secret:tls")); err != nil {
		t.Fatal(err)
	}
	scope := got.Scope("profiles/policy.json", []string{"listing"})
	if file, err := scope.SecretPath(tls); err != nil || file != "/etc/relay/secrets/tls.key" {
		t.Fatalf("got %q, %v", file, err)
	}
	if scope.Profile != "profiles/policy.json" || !slices.Equal(scope.Sets, []string{"listing"}) {
		t.Fatalf("scope %+v", scope)
	}
}

func TestParseRefusals(t *testing.T) {
	tests := []struct {
		name     string
		from, to string
		want     strict.Errors
	}{
		{"no version", `"v":1,`, ``, strict.Errors{{Path: "$", Problem: strict.MissingVersion}}},
		{"another version", `"v":1`, `"v":2`, strict.Errors{{Path: "$.v", Problem: instance.UnsupportedVersion}}},
		{"an unknown key", `"name":"sample"`, `"name":"sample","owner":"x"`,
			strict.Errors{{Path: "$.owner", Problem: strict.UnknownKey}}},
		{"no name", `"name":"sample",`, ``, strict.Errors{{Path: "$.name", Problem: instance.Missing}}},
		{"a name with a space", `"name":"sample"`, `"name":"a sample"`,
			strict.Errors{{Path: "$.name", Problem: instance.BadName}}},
		{"a name that climbs", `"name":"sample"`, `"name":".."`, strict.Errors{{Path: "$.name", Problem: instance.BadName}}},
		{"no region", `"region":"region-1",`, ``, strict.Errors{{Path: "$.host.region", Problem: instance.Missing}}},
		{"a host address", `"size":"small"`, `"size":"small","addresses":["192.0.2.10","2001:db8::10"]`, nil},
		{"a bad host address", `"size":"small"`, `"size":"small","addresses":["host"]`,
			strict.Errors{{Path: "$.host.addresses[0]", Problem: strict.ValueRefused}}},
		{"no hostnames", `"hostnames":["relay.example.org"],`, ``,
			strict.Errors{{Path: "$.hostnames", Problem: instance.Missing}}},
		{"a hostname in capitals", `"relay.example.org"`, `"Relay.example.org"`,
			strict.Errors{{Path: "$.hostnames[0]", Problem: instance.BadHostname}}},
		{"a hostname with a scheme", `"relay.example.org"`, `"https://relay.example.org"`,
			strict.Errors{{Path: "$.hostnames[0]", Problem: instance.BadHostname}}},
		{"an IPv4 address as a hostname", `"relay.example.org"`, `"192.0.2.10"`,
			strict.Errors{{Path: "$.hostnames[0]", Problem: instance.BadHostname}}},
		{"a label of digits before the last", `"relay.example.org"`, `"7.example.org"`, nil},
		{"a hostname of one label", `"relay.example.org"`, `"localhost"`,
			strict.Errors{{Path: "$.hostnames[0]", Problem: instance.BadHostname}}},
		{"a hostname twice", `"relay.example.org"`, `"relay.example.org","relay.example.org"`,
			strict.Errors{{Path: "$.hostnames[1]", Problem: instance.Repeated}}},
		{"no modules", `"modules":[{"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"}],`, ``,
			strict.Errors{{Path: "$.modules", Problem: instance.Missing}}},
		{"a bad secret name", `"tls":`, `"tls key":`, strict.Errors{{Path: "$.secrets", Problem: instance.BadName}}},
		{"a secret's name that starts with a hyphen", `"tls":`, `"-tls":`,
			strict.Errors{{Path: "$.secrets", Problem: instance.BadName}}},
		{"a backup", `"secrets"`, `"backup":{"target":"https://backups.example.org/relay","credentials":"#secret:tls",` +
			`"key":"#secret:tls","kinds":[0,30402],"files":["/var/lib/relay/bans","/var/lib/relay/cases"]},"secrets"`, nil},
		{"a backup to a folder", `"secrets"`, `"backup":{"target":"/var/backups/relay","key":"#secret:tls"},"secrets"`,
			nil},
		{"a backup with no target", `"secrets"`, `"backup":{"key":"#secret:tls"},"secrets"`,
			strict.Errors{{Path: "$.backup.target", Problem: instance.Missing}}},
		{"a backup over plain http", `"secrets"`,
			`"backup":{"target":"http://backups.example.org/relay","key":"#secret:tls"},"secrets"`,
			strict.Errors{{Path: "$.backup.target", Problem: instance.BadTarget}}},
		{"a backup with a password in its link", `"secrets"`,
			`"backup":{"target":"https://user:pass@backups.example.org/relay","key":"#secret:tls"},"secrets"`,
			strict.Errors{{Path: "$.backup.target", Problem: instance.BadTarget}}},
		{"a backup's credentials not named", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","credentials":"#secret:backup","key":"#secret:tls"},"secrets"`,
			strict.Errors{{Path: "$.backup.credentials", Problem: config.UnknownSecret}}},
		{"a backup with no key", `"secrets"`, `"backup":{"target":"/var/backups/relay"},"secrets"`,
			strict.Errors{{Path: "$.backup.key", Problem: instance.Missing}}},
		{"a backup key not named", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"#secret:backup"},"secrets"`,
			strict.Errors{{Path: "$.backup.key", Problem: config.UnknownSecret}}},
		{"a backup key written as its value", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"` + strings.Repeat("ab", 32) + `"},"secrets"`,
			strict.Errors{{Path: "$.backup.key", Problem: config.InlineKey}}},
		{"a backup of no kind", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"#secret:tls","kinds":[30402,70000]},"secrets"`,
			strict.Errors{{Path: "$.backup.kinds[1]", Problem: instance.BadKind}}},
		{"a backup of gift wraps", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"#secret:tls","kinds":[30402,1059]},"secrets"`,
			strict.Errors{{Path: "$.backup.kinds[1]", Problem: instance.BadBackupKind}}},
		{"a state file not named by its full path", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"#secret:tls","files":["bans"]},"secrets"`,
			strict.Errors{{Path: "$.backup.files[0]", Problem: instance.BadStatePath}}},
		{"a state file twice", `"secrets"`,
			`"backup":{"target":"/var/backups/relay","key":"#secret:tls","files":["/var/lib/bans","/var/lib/bans"]},` +
				`"secrets"`,
			strict.Errors{{Path: "$.backup.files[1]", Problem: instance.Repeated}}},
		{"canaries", `"secrets"`, `"canaries":{"every":"5m","accepted":1059,"refused":1},"secrets"`, nil},
		{"canaries with no interval", `"secrets"`, `"canaries":{"accepted":1059},"secrets"`,
			strict.Errors{{Path: "$.canaries.every", Problem: instance.Missing}}},
		{"canaries that accept and refuse one kind", `"secrets"`, `"canaries":{"every":"5m","accepted":1,"refused":1},"secrets"`,
			strict.Errors{{Path: "$.canaries.refused", Problem: instance.Repeated}}},
		{"an accepted kind relays pass on and never store", `"secrets"`,
			`"canaries":{"every":"5m","accepted":20001},"secrets"`,
			strict.Errors{{Path: "$.canaries.accepted", Problem: instance.NotStored}}},
		{"a refused kind relays pass on and never store", `"secrets"`,
			`"canaries":{"every":"5m","refused":20001},"secrets"`, nil},
		{"a canary of no kind", `"secrets"`, `"canaries":{"every":"5m","refused":70000},"secrets"`,
			strict.Errors{{Path: "$.canaries.refused", Problem: instance.BadKind}}},
		{"a canary listing", `"secrets"`, `"canaries":{"every":"5m","listing":{"kind":30402,` +
			`"category":"canary-reserved","tags":[["g","u4pruy"]]}},"secrets"`, nil},
		{"a canary listing of a kind that isn't addressable", `"secrets"`,
			`"canaries":{"every":"5m","listing":{"kind":1,"category":"canary-reserved"}},"secrets"`,
			strict.Errors{{Path: "$.canaries.listing.kind", Problem: instance.NotAddressable}}},
		{"a canary listing in no category", `"secrets"`, `"canaries":{"every":"5m","listing":{"kind":30402}},"secrets"`,
			strict.Errors{{Path: "$.canaries.listing.category", Problem: instance.Missing}}},
		{"a canary listing's tag with no name", `"secrets"`, `"canaries":{"every":"5m","listing":{"kind":30402,` +
			`"category":"canary-reserved","tags":[["g","u4pruy"],["","x"],[]]}},"secrets"`,
			strict.Errors{{Path: "$.canaries.listing.tags[1]", Problem: instance.BadTag},
				{Path: "$.canaries.listing.tags[2]", Problem: instance.BadTag}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(edited(t, test.from, test.to)))
			checkRefusals(t, err, test.want)
		})
	}
}
