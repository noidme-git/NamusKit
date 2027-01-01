package config_test

import (
	"encoding/json"
	"errors"
	"net/netip"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// rule is a profile's rule with one field of each of config's types.
type rule struct {
	Past     config.Duration `json:"past"`
	MaxBytes config.Size     `json:"maxBytes"`
	Allow    config.Ref      `json:"allow"`
	Key      config.Secret   `json:"key"`
}

// profile is a profile with rules, words and a value of any shape.
type profile struct {
	V     int               `json:"v"`
	Rules []rule            `json:"rules"`
	Words map[string]string `json:"words"`
	Extra json.RawMessage   `json:"extra"`
}

// decodeRule reads one rule's field, given as JSON, through strict, as a profile's loader reads it. FuzzValues's seeds
// hold each profile it refuses.
func decodeRule(t *testing.T, field, value string) (rule, error) {
	t.Helper()
	var got profile
	doc := []byte(`{"v":1,"rules":[{"` + field + `":` + value + `}]}`)
	err := strict.DecodeFile(doc, &got)
	if err != nil {
		testkit.CheckSeeds(t, "FuzzValues", doc)
		return rule{}, err
	}
	if len(got.Rules) != 1 {
		t.Fatalf("decoded %d rules", len(got.Rules))
	}
	return got.Rules[0], nil
}

// quoted writes text as a JSON string.
func quoted(t *testing.T, text string) string {
	t.Helper()
	data, err := json.Marshal(text)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// checkRefusal checks that err refuses one field of the first rule with the problem, or is nil when problem is "".
func checkRefusal(t *testing.T, err error, field string, problem strict.Problem) {
	t.Helper()
	if problem == "" {
		if err != nil {
			t.Fatalf("refused: %v", err)
		}
		return
	}
	want := strict.Errors{{Path: "$.rules[0]." + field, Problem: problem}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Fatalf("got %v, want %v", err, want)
	}
}

func TestDurations(t *testing.T) {
	const day = 24 * time.Hour
	tests := []struct {
		text    string
		want    time.Duration
		problem strict.Problem
	}{
		{"15m", 15 * time.Minute, ""},
		{"30d", 30 * day, ""},
		{"45s", 45 * time.Second, ""},
		{"36h", 36 * time.Hour, ""},
		{"90m", 90 * time.Minute, ""},
		{"0s", 0, ""},
		{"106751d", 106751 * day, ""},
		{"106752d", 0, config.BadDuration},
		{"9223372036854775808s", 0, config.BadDuration},
		{"15", 0, config.BadDuration},
		{"m", 0, config.BadDuration},
		{"", 0, config.BadDuration},
		{"15M", 0, config.BadDuration},
		{"1h30m", 0, config.BadDuration},
		{"5ms", 0, config.BadDuration},
		{"2w", 0, config.BadDuration},
		{"-5m", 0, config.BadDuration},
		{"+5m", 0, config.BadDuration},
		{" 5m", 0, config.BadDuration},
		{"5 m", 0, config.BadDuration},
		{"05m", 0, config.BadDuration},
		{"1.5h", 0, config.BadDuration},
		{"٥m", 0, config.BadDuration},
	}
	for _, test := range tests {
		t.Run(test.text, func(t *testing.T) {
			got, err := decodeRule(t, "past", quoted(t, test.text))
			checkRefusal(t, err, "past", test.problem)
			if time.Duration(got.Past) != test.want {
				t.Errorf("got %v, want %v", time.Duration(got.Past), test.want)
			}
		})
	}
	t.Run("a number", func(t *testing.T) {
		_, err := decodeRule(t, "past", "15")
		checkRefusal(t, err, "past", strict.WrongType)
	})
}

func TestSizes(t *testing.T) {
	tests := []struct {
		value   string
		want    config.Size
		problem strict.Problem
	}{
		{"16384", 16384, ""},
		{" 16384 ", 16384, ""},
		{"0", 0, ""},
		{"9223372036854775807", 9223372036854775807, ""},
		{"9223372036854775808", 0, config.BadSize},
		{"-1", 0, config.BadSize},
		{"1.5", 0, config.BadSize},
		{"1e3", 0, config.BadSize},
		{`"16KB"`, 0, config.BadSize},
		{`"16384"`, 0, config.BadSize},
		{"null", 0, config.BadSize},
		{"true", 0, config.BadSize},
	}
	for _, test := range tests {
		t.Run(test.value, func(t *testing.T) {
			got, err := decodeRule(t, "maxBytes", test.value)
			checkRefusal(t, err, "maxBytes", test.problem)
			if got.MaxBytes != test.want {
				t.Errorf("got %d, want %d", got.MaxBytes, test.want)
			}
		})
	}
}

// profileScope is a profile in a folder of profiles, with two sets, in an instance with one secret.
func profileScope() config.Scope {
	return config.Scope{
		Profile: "profiles/policy.json",
		Sets:    []string{"listing", "public"},
		Secrets: map[string]string{"push-key": "/srv/relay/secrets/push.key"},
	}
}

func TestRefs(t *testing.T) {
	tests := []struct {
		text    string
		want    config.Target
		problem strict.Problem
	}{
		{"@listing", config.Target{Set: "listing"}, ""},
		{"@public", config.Target{Set: "public"}, ""},
		{"@lists/prohibited.hi", config.Target{File: "profiles/lists/prohibited.hi"}, ""},
		{"@bans", config.Target{File: "profiles/bans"}, ""},
		{"@lists/numbers_en-1", config.Target{File: "profiles/lists/numbers_en-1"}, ""},
		{"@", config.Target{}, config.BadRef},
		{"listing", config.Target{}, config.BadRef},
		{"@@listing", config.Target{}, config.BadRef},
		{"@../secrets/push.key", config.Target{}, config.BadRef},
		{"@lists/../../x", config.Target{}, config.BadRef},
		{"@/etc/relay/x", config.Target{}, config.BadRef},
		{"@lists/", config.Target{}, config.BadRef},
		{"@lists//x", config.Target{}, config.BadRef},
		{"@./x", config.Target{}, config.BadRef},
		{"@.", config.Target{}, config.BadRef},
		{`@lists\x`, config.Target{}, config.BadRef},
		{"@a b", config.Target{}, config.BadRef},
		{"@lists/.hidden", config.Target{}, config.BadRef},
		{"@a\u0000", config.Target{}, config.BadRef},
		{"@lists/еn", config.Target{}, config.BadRef},
		{"#secret:push-key", config.Target{}, config.BadRef},
	}
	for _, test := range tests {
		t.Run(test.text, func(t *testing.T) {
			got, err := decodeRule(t, "allow", quoted(t, test.text))
			checkRefusal(t, err, "allow", test.problem)
			if test.problem == "" {
				if target := profileScope().Resolve(got.Allow); target != test.want {
					t.Errorf("got %+v, want %+v", target, test.want)
				}
			}
		})
	}
	t.Run("a list", func(t *testing.T) {
		_, err := decodeRule(t, "allow", `["listing"]`)
		checkRefusal(t, err, "allow", strict.WrongType)
	})
}

func TestFieldsADocumentLeavesOutNameNothing(t *testing.T) {
	got, err := decodeRule(t, "past", `"1s"`)
	if err != nil {
		t.Fatal(err)
	}
	if target := profileScope().Resolve(got.Allow); target != (config.Target{}) {
		t.Errorf("a missing reference names %+v", target)
	}
	scope := profileScope()
	scope.Secrets[""] = "/srv/relay/secrets/any.key"
	if path, err := scope.SecretPath(got.Key); !errors.Is(err, config.UnknownSecret) || path != "" {
		t.Errorf("a missing secret names %q, %v", path, err)
	}
}

func TestAListFileSitsBesideItsProfile(t *testing.T) {
	tests := []struct {
		profile string
		want    string
	}{
		{"policy.json", "lists/moderators"},
		{"", "lists/moderators"},
		{"a/b/policy.json", "a/b/lists/moderators"},
	}
	var ref config.Ref
	if err := ref.UnmarshalText([]byte("@lists/moderators")); err != nil {
		t.Fatal(err)
	}
	for _, test := range tests {
		got := config.Scope{Profile: test.profile}.Resolve(ref)
		if got != (config.Target{File: test.want}) {
			t.Errorf("%q: got %+v, want %s", test.profile, got, test.want)
		}
	}
}

func TestSecrets(t *testing.T) {
	tests := []struct {
		text    string
		want    string
		problem strict.Problem
	}{
		{"#secret:push-key", "/srv/relay/secrets/push.key", ""},
		{"#secret:", "", config.BadSecret},
		{"#secret:a/b", "", config.BadSecret},
		{"#secret:a b", "", config.BadSecret},
		{"#secret:-key", "", config.BadSecret},
		{"#secret:" + strings.Repeat("k", 65), "", config.BadSecret},
		{"#Secret:push-key", "", config.BadSecret},
		{"#secrets:push-key", "", config.BadSecret},
		{"secret:push-key", "", config.BadSecret},
		{"@push-key", "", config.BadSecret},
		{"/srv/relay/secrets/push.key", "", config.BadSecret},
	}
	for _, test := range tests {
		t.Run(test.text, func(t *testing.T) {
			got, err := decodeRule(t, "key", quoted(t, test.text))
			checkRefusal(t, err, "key", test.problem)
			if test.problem == "" {
				if path, err := profileScope().SecretPath(got.Key); err != nil || path != test.want {
					t.Errorf("got %q, %v, want %q", path, err, test.want)
				}
			}
		})
	}
	t.Run("a secret the instance doesn't name", func(t *testing.T) {
		got, err := decodeRule(t, "key", `"#secret:report-key"`)
		if err != nil {
			t.Fatal(err)
		}
		if path, err := profileScope().SecretPath(got.Key); !errors.Is(err, config.UnknownSecret) || path != "" {
			t.Errorf("got %q, %v, want %v", path, err, config.UnknownSecret)
		}
	})
}

// IsAppName is the one rule for an app's name, which the modules several apps share know it by: the blob server's
// namespace, the push relay's profile and the instance file that lists them all take the same names. It is the
// strictest of the rules those used to keep apart, so each takes every name it takes.
func TestAppNames(t *testing.T) {
	tests := []struct {
		text string
		want bool
	}{
		{"photos", true}, {"a", true}, {"chat2", true}, {"sealed-files", true}, {"a" + strings.Repeat("0", 31), true},
		{"", false}, {"Chat", false}, {"9lives", false}, {"-chat", false}, {"a.b", false}, {"a_b", false},
		{"a b", false}, {"a/b", false}, {"..", false}, {"é", false}, {"a" + strings.Repeat("0", 32), false},
	}
	for _, test := range tests {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		got := config.IsAppName(test.text)
		if got != test.want {
			t.Errorf("IsAppName(%q) = %v, want %v", test.text, got, test.want)
		}
		if got && !config.IsName(test.text) {
			t.Errorf("IsAppName(%q) takes a name IsName doesn't", test.text)
		}
	}
}

// IsName and IsRelativePath are the one rule for the plain names and relative paths an instance file and a
// profile give.
func TestPlainNamesAndRelativePaths(t *testing.T) {
	names := []struct {
		text string
		want bool
	}{
		{"push-key", true}, {"9lives", true}, {"a.b_c-d", true}, {strings.Repeat("k", 64), true},
		{"", false}, {"-key", false}, {".hidden", false}, {"_key", false}, {"..", false}, {"a b", false},
		{"a/b", false}, {"é", false}, {strings.Repeat("k", 65), false},
	}
	for _, test := range names {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		if got := config.IsName(test.text); got != test.want {
			t.Errorf("IsName(%q) = %v, want %v", test.text, got, test.want)
		}
	}
	paths := []struct {
		text string
		want bool
	}{
		{"profiles/policy.json", true}, {"bans", true}, {"a/b/c", true},
		{"", false}, {"/etc/relay", false}, {"a/", false}, {"a//b", false}, {"a/../b", false}, {"./a", false},
		{"a/.hidden", false}, {`a\b`, false}, {"a/x y", false}, {"a/" + strings.Repeat("k", 65), false},
	}
	for _, test := range paths {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		if got := config.IsRelativePath(test.text); got != test.want {
			t.Errorf("IsRelativePath(%q) = %v, want %v", test.text, got, test.want)
		}
	}
}

// IsAbsolutePath is the one rule for a folder or a file on a host that a file gives, such as a module's data folder,
// a blob store's root or a secret's file: absolute, written clean, not the root, with no control character.
func TestAbsolutePaths(t *testing.T) {
	tests := []struct {
		text string
		want bool
	}{
		{"/var/lib/relay", true}, {"/srv/blobs/photos", true}, {"/a", true}, {"/var/lib/relay gate", true},
		{"", false}, {"/", false}, {"var/lib/relay", false}, {"./relay", false}, {"/var/lib/relay/", false},
		{"/var/lib/../relay", false}, {"/var/./lib", false}, {"//var/lib", false}, {"/var//lib", false},
		{"/var/lib/blob\n", false}, {"/var/lib/\tblob", false}, {"/var/lib/blob\x00", false}, {"/var/lib/\x7f", false},
	}
	for _, test := range tests {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		if got := config.IsAbsolutePath(test.text); got != test.want {
			t.Errorf("IsAbsolutePath(%q) = %v, want %v", test.text, got, test.want)
		}
	}
}

// Overlaps is the one rule for two folders whose contents would mix: one folder, or one inside the other. A folder
// whose name starts as another's doesn't overlap it.
func TestOverlaps(t *testing.T) {
	tests := []struct {
		a, b string
		want bool
	}{
		{"/var/lib/relay", "/var/lib/relay", true},
		{"/var/lib/relay", "/var/lib/relay/gate", true},
		{"/var/lib/relay/gate", "/var/lib/relay", true},
		{"/srv", "/srv/blobs/photos", true},
		{"/var/lib/relay", "/var/lib/relay-gate", false},
		{"/var/lib/relay-gate", "/var/lib/relay", false},
		{"/var/lib/relay", "/var/lib/gate", false},
		{"/srv/blobs/photos", "/srv/blobs/transit", false},
	}
	for _, test := range tests {
		testkit.CheckSeeds(t, "FuzzNames", []byte(test.a+"\x00"+test.b))
		if got := config.Overlaps(test.a, test.b); got != test.want {
			t.Errorf("Overlaps(%q, %q) = %v, want %v", test.a, test.b, got, test.want)
		}
	}
}

// IsFieldName is the one rule for an HTTP field's name, such as the client-address header the instance file and the
// search relay's command line name: RFC 9110's token, any of its marks and either case.
func TestFieldNames(t *testing.T) {
	for text, want := range map[string]bool{
		"x-client-address": true, "X-Client-Address": true, "x": true, "0": true, "!#$%&'*+-.^_`|~09azAZ": true,
		"": false, "x client": false, "x-client:": false, "x\tclient": false, "x\r\nhost": false, `x"client"`: false,
		"x(client)": false, "x/client": false, "x,client": false, "x@client": false, "x-clïent": false, "x\x7f": false,
	} {
		if got := config.IsFieldName(text); got != want {
			t.Errorf("IsFieldName(%q) = %v, want %v", text, got, want)
		}
	}
}

// IsHostname is the one rule for a hostname a file gives: lower-case DNS labels with no port, final dot or wildcard,
// and not an address. One label is a hostname; a package that wants a name under a domain asks for a dot itself.
func TestHostnames(t *testing.T) {
	long := strings.Repeat("a", 63)
	tests := []struct {
		text string
		want bool
	}{
		{"relay.example.org", true}, {"7.example.org", true}, {"a-b.example.org", true}, {"localhost", true},
		{"example.org1", true}, {long + ".example.org", true},
		{strings.Repeat(long+".", 3) + strings.Repeat("a", 61), true},
		{"", false}, {"Relay.example.org", false}, {"relay.example.org.", false}, {".example.org", false},
		{"relay..example.org", false}, {"-relay.example.org", false}, {"relay-.example.org", false},
		{"*.example.org", false}, {"relay.example.org:443", false}, {"https://relay.example.org", false},
		{"relay_1.example.org", false}, {"relay.exämple.org", false}, {"192.0.2.10", false}, {"10", false},
		{"[2001:db8::1]", false}, {long + "a.example.org", false},
		{strings.Repeat(long+".", 3) + strings.Repeat("a", 62), false},
	}
	for _, test := range tests {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		if got := config.IsHostname(test.text); got != test.want {
			t.Errorf("IsHostname(%q) = %v, want %v", test.text, got, test.want)
		}
	}
}

// IsServiceURL is the one rule for a URL a program of the relay sends requests to, such as a webhook, a canary's or
// an alert's: https, or http only to a loopback address written as one, so cleartext goes no further than the
// machine; with a host, and no user info, fragment or opaque part.
func TestServiceURLs(t *testing.T) {
	// v4 writes an IPv4 address, so the tree holds none outside the documentation ranges as text.
	v4 := func(a, b, c, d byte) string { return netip.AddrFrom4([4]byte{a, b, c, d}).String() }
	tests := []struct {
		text string
		want bool
	}{
		{"https://alerts.example.org/hook", true},
		{"https://alerts.example.org:8443/hook?to=desk", true},
		{"https://192.0.2.10/hook", true},
		{"http://" + v4(127, 0, 0, 1) + ":8080/hook", true},
		{"http://[::1]:8080/hook", true},
		{"http://" + v4(127, 0, 0, 2) + "/hook", true},
		{"http://[::ffff:" + v4(127, 0, 0, 1) + "]/hook", true},
		{"http://alerts.example.org/hook", false},
		{"http://localhost:8080/hook", false},
		{"http://192.0.2.10/hook", false},
		{"https://ops@alerts.example.org/hook", false},
		{"https://alerts.example.org/hook#part", false},
		{"https:alerts.example.org/hook", false},
		{"https:///hook", false},
		{"ftp://alerts.example.org/hook", false},
		{"wss://relay.example.org/", false},
		{"//alerts.example.org/hook", false},
		{"alerts.example.org/hook", false},
		{"https://alerts.example.org/\x7f", false},
		{"https://alerts example.org/hook", false},
		{"", false},
	}
	for _, test := range tests {
		testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		if got := config.IsServiceURL(test.text); got != test.want {
			t.Errorf("IsServiceURL(%q) = %v, want %v", test.text, got, test.want)
		}
	}
}

// IsOrigin is the one rule for the https origin a file says a service is reached at: https, a hostname, and a port
// where it needs one, written as a request's credential writes them before its path, with nothing after.
func TestOrigins(t *testing.T) {
	tests := []struct {
		text string
		want bool
	}{
		{"https://relay.example.org", true}, {"https://localhost", true}, {"https://relay.example.org:8443", true},
		{"https://relay.example.org:1", true}, {"https://relay.example.org:65535", true},
		{"", false}, {"https://", false}, {"https://:443", false}, {"relay.example.org", false},
		{"//relay.example.org", false}, {"https:relay.example.org", false}, {"http://relay.example.org", false},
		{"HTTPS://relay.example.org", false}, {"https://Relay.example.org", false}, {"https://192.0.2.10", false},
		{"https://[2001:db8::1]:8443", false}, {"https://ops@relay.example.org", false},
		{"https://relay.example.org/", false}, {"https://relay.example.org/watch", false},
		{"https://relay.example.org?", false}, {"https://relay.example.org#", false},
		{"https://relay.example.org:8443?to=desk", false}, {"https://relay.example.org:", false},
		{"https://relay.example.org:0", false}, {"https://relay.example.org:0443", false},
		{"https://relay.example.org:+443", false}, {"https://relay.example.org:65536", false},
		{"https://relay.example.org:https", false}, {"https://relay.example.org:443:443", false},
		{" https://relay.example.org", false}, {"https://relay.example.org\n", false},
	}
	for _, test := range tests {
		if !test.want {
			testkit.CheckSeeds(t, "FuzzNames", []byte(test.text))
		}
		if got := config.IsOrigin(test.text); got != test.want {
			t.Errorf("IsOrigin(%q) = %v, want %v", test.text, got, test.want)
		}
	}
}

func TestInlineKeys(t *testing.T) {
	hex := strings.Repeat("0f", 32)
	nostrSecret := "nsec1" + strings.Repeat("q", 58)
	pem := "-----BEGIN " + "PRIVATE KEY-----\nAAAA\n-----END " + "PRIVATE KEY-----\n"
	certificate := "-----BEGIN " + "CERTIFICATE-----\nAAAA\n"
	token := "Bearer " + "eyJhbGciOiJFUzI1NiJ9.e30.c2lnbmF0dXJl"
	tests := []struct {
		name  string
		input string
		want  strict.Errors
	}{
		{"a clean profile", `{"v":1,"rules":[{"past":"3d","maxBytes":16384,"allow":"@moderators",` +
			`"key":"#secret:push-key"}],"words":{"kinds":"kind {kind} is not accepted","auth":"a bearer token is ` +
			`missing","nostr":"an nsec1 key is never sent","short":"` + hex[:63] + `"},"extra":{"pattern":` +
			`"^[A-Za-z0-9_-]{1,57}$","n":123456789}}`, nil},
		{"64 hex digits", `{"v":1,"words":{"a":"` + hex + `"}}`, inline("$.words.a")},
		{"64 hex digits in capitals", `{"v":1,"words":{"a":"` + strings.ToUpper(hex) + `"}}`, inline("$.words.a")},
		{"64 hex digits inside other text", `{"v":1,"words":{"a":"key=` + hex + `;"}}`, inline("$.words.a")},
		{"128 hex digits", `{"v":1,"words":{"a":"` + hex + hex + `"}}`, inline("$.words.a")},
		{"a Nostr secret key", `{"v":1,"words":{"a":"` + nostrSecret + `"}}`, inline("$.words.a")},
		{"a Nostr secret key in capitals", `{"v":1,"words":{"a":"` + strings.ToUpper(nostrSecret) + `"}}`,
			inline("$.words.a")},
		{"a Nostr secret key cut short", `{"v":1,"words":{"a":"nsec1qpzry9"}}`, inline("$.words.a")},
		{"a private key block", `{"v":1,"words":{"a":` + quoted(t, pem) + `}}`, inline("$.words.a")},
		{"any other block", `{"v":1,"words":{"a":` + quoted(t, certificate) + `}}`, inline("$.words.a")},
		{"a bearer token", `{"v":1,"words":{"a":"` + token + `"}}`, inline("$.words.a")},
		{"a bearer token after a header's name", `{"v":1,"words":{"a":"Authorization:bearer\t` +
			strings.Repeat("A1", 8) + `"}}`, inline("$.words.a")},
		{"bearer only as the end of a longer word", `{"v":1,"words":{"a":"forbearer ` + strings.Repeat("A1", 8) +
			`","b":"bearerbearer ` + strings.Repeat("A1", 8) + `","c":"xBearerBearer\t` + strings.Repeat("A1", 8) +
			`"}}`, nil},
		{"a key-shaped key", `{"v":1,"words":{"` + hex + `":"x"}}`, inline("$.words[?]")},
		{"a key-shaped value under a key-shaped key", `{"v":1,"words":{"` + hex + `":"` + nostrSecret + `"}}`,
			inline("$.words[?]", "$.words[?]")},
		{"a key-shaped unknown key", `{"v":1,"` + hex + `":1}`, strict.Errors{
			{Path: "$[?]", Problem: config.InlineKey}, {Path: "$[?]", Problem: strict.UnknownKey},
		}},
		{"deep where any value goes", `{"v":1,"extra":{"a":[{"b":"` + hex + `"}]}}`, inline("$.extra.a[0].b")},
		{"a number of 64 digits", `{"v":1,"extra":` + strings.Repeat("9", 64) + `}`, inline("$.extra")},
		{"a secret inlined where a reference goes", `{"v":1,"rules":[{"allow":"@` + hex + `"}]}`,
			inline("$.rules[0].allow")},
		{"a secret inlined as a secret's name", `{"v":1,"rules":[{"key":"#secret:` + nostrSecret + `"}]}`,
			inline("$.rules[0].key")},
		{"every one at once", `{"v":1,"words":{"a":"` + hex + `","b":"` + token + `"},"extra":["` + nostrSecret +
			`"]}`, inline("$.words.a", "$.words.b", "$.extra[0]")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzValues", []byte(test.input))
			var got profile
			err := strict.DecodeFile([]byte(test.input), &got, config.RefuseInlineKeys())
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused a clean profile: %v", err)
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Fatalf("got %v\nwant %v", err, test.want)
			}
			for _, secret := range []string{hex, nostrSecret, token, "AAAA"} {
				if strings.Contains(strings.ToLower(err.Error()), strings.ToLower(secret)) {
					t.Errorf("repeated a refused value: %q", err)
				}
			}
		})
	}
}

// inline is a refusal of a key-shaped value at each path.
func inline(paths ...string) strict.Errors {
	refusals := make(strict.Errors, len(paths))
	for index, path := range paths {
		refusals[index] = strict.Error{Path: path, Problem: config.InlineKey}
	}
	return refusals
}
