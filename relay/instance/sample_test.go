package instance_test

import (
	"net/netip"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
)

// The neutral sample instance, beside the other templates.
const sampleFile = "../templates/instance/sample.json"

// documentationRanges are the address ranges kept for documentation: RFC 5737's for IPv4 and RFC 3849's for IPv6.
func documentationRanges() []netip.Prefix {
	return []netip.Prefix{
		netip.MustParsePrefix("192.0.2.0/24"),
		netip.MustParsePrefix("198.51.100.0/24"),
		netip.MustParsePrefix("203.0.113.0/24"),
		netip.MustParsePrefix("2001:db8::/32"),
	}
}

// isDocumentationHost reports whether a hostname is example.org, or a name under it (RFC 2606).
func isDocumentationHost(hostname string) bool {
	return hostname == "example.org" || strings.HasSuffix(hostname, ".example.org")
}

// duration reads a config.Duration as an instance file writes it.
func duration(t *testing.T, text string) *config.Duration {
	t.Helper()
	var d config.Duration
	if err := d.UnmarshalText([]byte(text)); err != nil {
		t.Fatal(err)
	}
	return &d
}

// secret reads a config.Secret as an instance file writes it.
func secret(t *testing.T, text string) config.Secret {
	t.Helper()
	var s config.Secret
	if err := s.UnmarshalText([]byte(text)); err != nil {
		t.Fatal(err)
	}
	return s
}

// kind is a pointer to an event kind, as a canary gives it.
func kind(k int) *int {
	return &k
}

func TestTheSampleInstance(t *testing.T) {
	data, err := os.ReadFile(sampleFile)
	if err != nil {
		t.Fatal(err)
	}
	got, err := instance.Parse(data)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	want := instance.Instance{
		V:    1,
		Name: "sample",
		Host: instance.Host{Provider: "example-cloud", Region: "region-1", Size: "1vcpu-1gb",
			Addresses: []netip.Addr{netip.MustParseAddr("192.0.2.10"), netip.MustParseAddr("2001:db8::10")}},
		Hostnames: []string{"relay.example.org", "blobs.example.org"},
		Modules: []instance.Module{
			{Module: instance.Relay, Data: "/var/lib/sample/relay", Port: 7777,
				NIP11: &instance.NIP11{Name: "Sample relay", Description: "A relay for a sample app.",
					Contact: "ops@example.org"},
				Software: &instance.Software{Version: "1.0.0", Commit: "0123456789abcdef0123456789abcdef01234567"},
				Retention: instance.Retention{Events: []instance.EventRetention{
					{Kinds: []int{1059}, After: *duration(t, "7d")}}}},
			{Module: instance.Gate, Data: "/var/lib/sample/gate", Profile: "profiles/gate.json", Port: 7778,
				Route: &instance.Route{Hostname: "relay.example.org", Path: "/"}},
			{Module: instance.Policy, Data: "/var/lib/sample/policy", Profile: "profiles/policy.json"},
			{Module: instance.Search, Data: "/var/lib/sample/search", Profile: "profiles/search.json", Port: 7779,
				Route:               &instance.Route{Hostname: "relay.example.org", Path: "/search"},
				ClientAddressHeader: "x-client-address"},
			{Module: instance.Blob, Data: "/var/lib/sample/blob", Port: 7780, Route: &instance.Route{Hostname: "blobs.example.org", Path: "/"},
				Apps: []instance.App{{Name: "sample", Profile: "profiles/blob.json"}}},
			{Module: instance.Push, Data: "/var/lib/sample/push", Port: 7781, Route: &instance.Route{Hostname: "relay.example.org", Path: "/push/v1"},
				Apps: []instance.App{{Name: "sample", Profile: "profiles/push.json"}}},
			{Module: instance.Moderation, Data: "/var/lib/sample/moderation", Profile: "profiles/moderation.json",
				Retention: instance.Retention{Cases: duration(t, "30d"), Evidence: duration(t, "180d")}},
		},
		Backup: &instance.Backup{Target: "https://backups.example.org/sample",
			Credentials: secret(t, "#secret:backup-credentials"), Key: secret(t, "#secret:backup-key"),
			Kinds: []int{0, 1985, 30402}, Files: []string{"/var/lib/sample/relay/bans/bans.jsonl",
				"/var/lib/sample/moderation/cases/cases.journal"}},
		Canaries: &instance.Canaries{Every: *duration(t, "5m"), Accepted: kind(1), Refused: kind(4),
			Listing: &instance.CanaryListing{Kind: 30402, Category: "canary-reserved", Tags: [][]string{{"g", "u4pruy"}}},
			Key:     secret(t, "#secret:monitor-key"),
			Alerts:  &instance.Alerts{Webhook: &config.Webhook{URL: secret(t, "#secret:alerts-webhook")}}},
		Secrets: map[string]instance.SecretPath{
			"backup-credentials": "/etc/relay/secrets/backup-credentials",
			"backup-key":         "/etc/relay/secrets/backup-key.pub",
			"push-signing-key":   "/etc/relay/secrets/push-signing.key",
			"monitor-key":        "/etc/relay/secrets/monitor.key",
			"alerts-webhook":     "/etc/relay/secrets/alerts-webhook",
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("read\n%+v\nwant\n%+v", got, want)
	}
}

func TestTheSampleIsNeutral(t *testing.T) {
	data, err := os.ReadFile(sampleFile)
	if err != nil {
		t.Fatal(err)
	}
	got, err := instance.Parse(data)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	for _, address := range got.Host.Addresses {
		if !slices.ContainsFunc(documentationRanges(), func(p netip.Prefix) bool { return p.Contains(address) }) {
			t.Errorf("an address outside the documentation ranges: %v", address)
		}
	}
	hostnames := slices.Clone(got.Hostnames)
	for _, module := range got.Modules {
		if module.Route != nil {
			hostnames = append(hostnames, module.Route.Hostname)
		}
		if module.ConnectionLog {
			t.Errorf("the sample turns a connection log on: %s", module.Module)
		}
	}
	if !strings.HasPrefix(got.Backup.Target, "https://backups.example.org/") {
		t.Errorf("a backup target outside the documentation names")
	}
	for _, hostname := range hostnames {
		if !isDocumentationHost(hostname) {
			t.Errorf("a hostname outside the documentation names: %s", hostname)
		}
	}
	if contact := got.Modules[0].NIP11.Contact; !strings.HasSuffix(contact, "@example.org") {
		t.Errorf("a contact outside the documentation names: %s", contact)
	}
}
