package main

import (
	"encoding/hex"
	"errors"
	"maps"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// testServerKey is the push relay's key a test's profile names, made from the test's own words.
func testServerKey() pushenv.ServerKey {
	return pushenvtest.NewKey(1, "area matcher tests").ServerKey()
}

// testLabels are the push relay's labels a test's secrets hold.
func testLabels() pushenv.Labels {
	return pushenv.Labels{Request: []byte("test-push/v1/request"), Answer: []byte("test-push/v1/answer")}
}

// sampleProfile is the sample profile's text: the defaults written out.
func sampleProfile(t *testing.T) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", "profile.json"))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// editedProfile is the sample profile with one piece of its text replaced.
func editedProfile(t *testing.T, from, to string) string {
	t.Helper()
	sample := sampleProfile(t)
	if !strings.Contains(sample, from) {
		t.Fatalf("the sample profile has no %q", from)
	}
	return strings.Replace(sample, from, to, 1)
}

// profileFolder writes a profile into a new folder with what it names beside it: the push template set the kit gives
// for listings, and the files of the secrets the instance names, by the names the sample gives them. files replaces
// or adds files by their paths in the folder. It returns the profile's scope.
func profileFolder(t *testing.T, text string, files map[string]string) config.Scope {
	t.Helper()
	key, labels := testServerKey(), testLabels()
	all := map[string]string{
		"profile.json":               text,
		"listings.json":              listingsSet(t),
		"secrets/push-relay-key":     hex.EncodeToString(key.Key[:]) + "\n",
		"secrets/push-request-label": string(labels.Request) + "\n",
		"secrets/push-answer-label":  string(labels.Answer),
	}
	maps.Copy(all, files)
	dir := testkit.TempDir(t, all)
	secrets := map[string]string{}
	for _, name := range []string{"push-relay-key", "push-request-label", "push-answer-label"} {
		secrets[name] = filepath.Join(dir, "secrets", name)
	}
	return config.Scope{Profile: filepath.ToSlash(filepath.Join(dir, "profile.json")), Secrets: secrets}
}

// listingsSet is the text of the push template set the kit gives for listings.
func listingsSet(t *testing.T) string {
	t.Helper()
	set, err := os.ReadFile(filepath.Join("..", "..", "templates", "push", "listings.json"))
	if err != nil {
		t.Fatal(err)
	}
	return string(set)
}

// areaMatchRules is the text of the thread and collapse rules of the listings set's area.match template.
const areaMatchRules = `"thread": {"rule": "server", "id": "alerts"}, "collapse": {"rule": "asked"}`

// setWithAreaMatchRules is the listings set with the thread and collapse rules of its area.match template replaced
// by rules.
func setWithAreaMatchRules(t *testing.T, rules string) string {
	t.Helper()
	set, from := listingsSet(t), `"locKey": "push.area.match", `+areaMatchRules
	if strings.Count(set, from) != 1 {
		t.Fatalf("the listings set doesn't hold %q once", from)
	}
	return strings.Replace(set, from, `"locKey": "push.area.match", `+rules, 1)
}

// readProfileIn loads the profile scope names, as the matcher does.
func readProfileIn(t *testing.T, scope config.Scope) (profile, error) {
	t.Helper()
	data, err := os.ReadFile(scope.Profile)
	if err != nil {
		t.Fatal(err)
	}
	return loadProfile(scope)(data)
}

// TestTheSampleProfileLoads: the sample profile loads as the push relay it names, with the key and the labels its
// secrets' files hold, the template and the keys of its values from the set beside it, and the limits it writes out,
// which are the defaults.
func TestTheSampleProfileLoads(t *testing.T) {
	got, err := readProfileIn(t, profileFolder(t, sampleProfile(t), nil))
	if err != nil {
		t.Fatalf("the sample profile is refused: %v", err)
	}
	want := profile{
		push: pushTarget{
			url:    "https://push.example.org/push/v1",
			key:    testServerKey(),
			labels: testLabels(),
			template: alertTemplate{name: "area.match", idKey: "watch", countKey: "count",
				collapse: push.IDRule{Rule: push.RuleAsked}},
		},
		limits: watch.DefaultLimits(),
		window: httpauth.Window{Before: time.Minute, After: time.Minute},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the sample profile loads as\n%+v\nwant\n%+v", got, want)
	}
}

// TestAProfileTakesItsTemplatesCollapseRule: an alert follows its template's collapse rule, which the profile takes
// from the set: a prefix that leaves room for an alert ID among them, up to the 64 bytes of an ID.
func TestAProfileTakesItsTemplatesCollapseRule(t *testing.T) {
	longest := strings.Repeat("a", 64-len(watch.AlertID("")))
	tests := []struct {
		name     string
		collapse string
		want     push.IDRule
	}{
		{"asked", `"collapse": {"rule": "asked"}`, push.IDRule{Rule: push.RuleAsked}},
		{"asked, with the longest prefix", `"collapse": {"rule": "asked", "prefix": "` + longest + `"}`,
			push.IDRule{Rule: push.RuleAsked, Prefix: longest}},
		{"the template's own", `"collapse": {"rule": "server", "id": "area"}`,
			push.IDRule{Rule: push.RuleServer, ID: "area"}},
		{"none", `"collapse": {"rule": "none"}`, push.IDRule{Rule: push.RuleNone}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			set := setWithAreaMatchRules(t, `"thread": {"rule": "server", "id": "alerts"}, `+test.collapse)
			got, err := readProfileIn(t, profileFolder(t, sampleProfile(t), map[string]string{"listings.json": set}))
			if err != nil {
				t.Fatalf("the profile is refused: %v", err)
			}
			if got.push.template.collapse != test.want {
				t.Errorf("the template's collapse rule is %+v, want %+v", got.push.template.collapse, test.want)
			}
		})
	}
}

// TestAProfileGivesEachLimit: each limit a profile gives is the matcher's, the credential's age and the skew its
// window; and a profile that gives none keeps the defaults.
func TestAProfileGivesEachLimit(t *testing.T) {
	sample := sampleProfile(t)
	start, end := strings.Index(sample, `"limits"`), strings.LastIndex(sample, "}")
	if start < 0 || end < start {
		t.Fatal("the sample profile has no limits")
	}
	withLimits := func(limits string) string {
		return strings.TrimRight(sample[:start], " \n,") + limits + "\n}\n"
	}
	given := withLimits(`, "limits": {"lengths": [4, 5], "maxValues": 8, "maxWordBytes": 40, "maxPassBytes": 600,
		"maxLifetime": "7d", "skew": "2m", "credentialAge": "90s", "maxCounted": 10, "minQuietPeriod": "1h"}`)
	got, err := readProfileIn(t, profileFolder(t, given, nil))
	if err != nil {
		t.Fatalf("the profile is refused: %v", err)
	}
	wantLimits := watch.Limits{Lengths: [2]int{4, 5}, MaxValues: 8, MaxWordBytes: 40, MaxPassBytes: 600,
		MaxLifetime: 7 * 24 * time.Hour, Skew: 2 * time.Minute, MaxCounted: 10, MinQuietPeriod: time.Hour}
	if got.limits != wantLimits || got.window != (httpauth.Window{Before: 90 * time.Second, After: 2 * time.Minute}) {
		t.Errorf("the limits are %+v with the window %+v, want %+v with 90s before and 2m after", got.limits,
			got.window, wantLimits)
	}

	got, err = readProfileIn(t, profileFolder(t, withLimits(""), nil))
	if err != nil {
		t.Fatalf("a profile with no limits is refused: %v", err)
	}
	if got.limits != watch.DefaultLimits() || got.window != (httpauth.Window{Before: time.Minute, After: time.Minute}) {
		t.Errorf("a profile with no limits keeps %+v with the window %+v, want the defaults", got.limits, got.window)
	}
}

// TestAProfileIsRefused: a profile that breaks a rule is refused where it breaks it, never with what it holds there.
// A label, like a key, is named by its secret's path, so one written in the profile is refused, key-shaped or not.
func TestAProfileIsRefused(t *testing.T) {
	key := testServerKey()
	inlineKey := hex.EncodeToString(key.Key[:])
	tests := []struct {
		name    string
		from    string
		to      string
		files   map[string]string
		path    string
		problem strict.Problem
	}{
		{"an inline label", `"#secret:push-request-label"`, `"test-push/v1/request"`, nil,
			"$.push.labels.request", config.BadSecret},
		{"a key-shaped label", `"#secret:push-answer-label"`, `"` + inlineKey + `"`, nil,
			"$.push.labels.answer", config.InlineKey},
		{"an inline key", `"#secret:push-relay-key"`, `"` + inlineKey + `"`, nil, "$.push.key", config.InlineKey},
		{"a secret the instance doesn't name", `"#secret:push-answer-label"`, `"#secret:another-label"`, nil,
			"$.push.labels.answer", config.UnknownSecret},
		{"another version", `"v": 1`, `"v": 2`, nil, "$.v", unknownVersion},
		{"no url", `"url": "https://push.example.org/push/v1",`, ``, nil, "$.push.url", badPushURL},
		{"cleartext to another machine", `"https://push.example.org/push/v1"`,
			`"http://push.example.org/push/v1"`, nil, "$.push.url", badPushURL},
		{"credentials in the url", `"https://push.example.org/push/v1"`,
			`"https://user:secret@push.example.org/push/v1"`, nil, "$.push.url", badPushURL},
		{"no keyID", `"keyID": 1,`, ``, nil, "$.push.keyID", noKeyID},
		{"a keyID past a byte", `"keyID": 1`, `"keyID": 256`, nil, "$.push.keyID", strict.BadNumber},
		{"no templates", `"templates": "@listings.json",`, ``, nil, "$.push.templates", noTemplates},
		{"a template the set doesn't give", `"area.match"`, `"area.unknown"`, nil, "$.push.template",
			unknownTemplate},
		{"a template whose values the matcher can't give", `"area.match"`, `"chat.message"`, nil,
			"$.push.template", templateValues},
		{"a template that asks for a thread ID", "", "", map[string]string{"listings.json": setWithAreaMatchRules(t,
			`"thread": {"rule": "asked"}, "collapse": {"rule": "asked"}`)}, "$.push.template", templateThread},
		{"a collapse prefix that leaves no room for an alert ID", "", "", map[string]string{
			"listings.json": setWithAreaMatchRules(t, `"thread": {"rule": "server", "id": "alerts"}, `+
				`"collapse": {"rule": "asked", "prefix": "`+strings.Repeat("a", 43)+`"}`)},
			"$.push.template", templateCollapse},
		{"a credential age of zero", `"credentialAge": "1m"`, `"credentialAge": "0s"`, nil,
			"$.limits.credentialAge", notAboveZero},
		{"a key no request seals to", "", "", map[string]string{"secrets/push-relay-key": strings.Repeat("0", 64)},
			"$.push.key", badServerKey},
		{"an empty label", "", "", map[string]string{"secrets/push-answer-label": "\n"}, "$.push.labels.answer",
			emptyLabel},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			text := sampleProfile(t)
			if tc.from != "" {
				text = editedProfile(t, tc.from, tc.to)
			}
			got, err := readProfileIn(t, profileFolder(t, text, tc.files))
			refusals, isRefusal := errors.AsType[strict.Errors](err)
			if !isRefusal || len(refusals) != 1 || refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("got %v, want %q at %s", err, tc.problem, tc.path)
			}
			if !reflect.DeepEqual(got, profile{}) {
				t.Errorf("a refused profile gives %+v, want none", got)
			}
		})
	}
}

// TestAProfileWhoseFilesDontReadIsRefused: a profile whose secrets' files or template set don't read is refused, its
// error naming the profile's field and the file's own refusal.
func TestAProfileWhoseFilesDontReadIsRefused(t *testing.T) {
	tests := []struct {
		name  string
		files map[string]string
		mode  string // a file given the mode 0644
		path  string
		want  error
	}{
		{"a key file others may read", nil, "secrets/push-relay-key", "$.push.key", keyfile.ErrMode},
		{"a key file that isn't hex", map[string]string{"secrets/push-relay-key": "a key\n"}, "", "$.push.key",
			keyfile.ErrHex},
		{"a label file others may read", nil, "secrets/push-request-label", "$.push.labels.request",
			keyfile.ErrMode},
		{"a template set that doesn't read", map[string]string{"listings.json": `{"v": 1}`}, "", "$.push.templates",
			nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			scope := profileFolder(t, sampleProfile(t), tc.files)
			if tc.mode != "" {
				if err := os.Chmod(filepath.Join(filepath.Dir(scope.Profile), tc.mode), 0o644); err != nil {
					t.Fatal(err)
				}
			}
			_, err := readProfileIn(t, scope)
			if err == nil || !strings.HasPrefix(err.Error(), tc.path+": ") {
				t.Fatalf("got %v, want a refusal at %s", err, tc.path)
			}
			if tc.want != nil && !errors.Is(err, tc.want) {
				t.Errorf("got %v, want %v", err, tc.want)
			}
		})
	}
}

// TestAProfileWithLimitsNoWatchReadsWithIsRefused: limits package watch refuses are refused, with its reason.
func TestAProfileWithLimitsNoWatchReadsWithIsRefused(t *testing.T) {
	_, err := readProfileIn(t, profileFolder(t, editedProfile(t, `"lengths": [3, 6]`, `"lengths": [6, 3]`), nil))
	if !errors.Is(err, watch.ErrLimits) || !strings.HasPrefix(err.Error(), "$.limits: ") {
		t.Fatalf("got %v, want watch's refusal of the limits at $.limits", err)
	}
}
