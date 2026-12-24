package push_test

import (
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// sampleProfile is an app's push profile, with the sample set's two flags.
const sampleProfile = `{"v": 1,
 "id": "sample",
 "apns": {"topic": "org.example.sample", "environment": "production", "team": "ABCDE12345", "keyID": "FGHIJ67890",
  "key": "#secret:push-team-key"},
 "templates": "@push/sample.json",
 "flags": [{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]
}`

// profileScope is what the sample profile resolves its references against: the instance names one secret.
func profileScope() config.Scope {
	return config.Scope{Profile: "apps/sample.json", Secrets: map[string]string{"push-team-key": "/run/secrets/team.p8"}}
}

// secret reads a config.Secret as a profile writes it.
func secret(t *testing.T, text string) config.Secret {
	t.Helper()
	var s config.Secret
	if err := s.UnmarshalText([]byte(text)); err != nil {
		t.Fatal(err)
	}
	return s
}

// ref reads a config.Ref as a profile writes it.
func ref(t *testing.T, text string) config.Ref {
	t.Helper()
	var r config.Ref
	if err := r.UnmarshalText([]byte(text)); err != nil {
		t.Fatal(err)
	}
	return r
}

// sampleTemplates reads the sample template set, or fails.
func sampleTemplates(t *testing.T) push.TemplateSet {
	t.Helper()
	set, err := push.ParseTemplateSet([]byte(sampleSet))
	if err != nil {
		t.Fatal(err)
	}
	return set
}

func TestAProfileReads(t *testing.T) {
	got, err := push.ParseAppProfile([]byte(sampleProfile), profileScope())
	if err != nil {
		t.Fatal(err)
	}
	want := push.AppProfile{V: 1, ID: "sample",
		APNs: push.APNs{Topic: "org.example.sample", Environment: push.Production, Team: "ABCDE12345",
			KeyID: "FGHIJ67890", Key: secret(t, "#secret:push-team-key")},
		Templates: ref(t, "@push/sample.json"),
		Flags:     []push.Flag{{Name: "call", Bit: 1}, {Name: "note", Bit: 2}},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v\nwant %+v", got, want)
	}
	if file, err := profileScope().SecretPath(got.APNs.Key); err != nil || file != "/run/secrets/team.p8" {
		t.Errorf("the team key's path: %q, %v", file, err)
	}
	if target := profileScope().Resolve(got.Templates); target.File != "apps/push/sample.json" {
		t.Errorf("the template set's file: %q", target.File)
	}
	if voip := got.APNs.VoIPTopic(); voip != "org.example.sample.voip" {
		t.Errorf("the wake's topic: %q", voip)
	}
}

func TestAKeyWrittenIntoAProfileIsRefused(t *testing.T) {
	pem := "-----BEGIN " + "PRIVATE KEY-----\\nAAAA\\n-----END " + "PRIVATE KEY-----\\n"
	for name, value := range map[string]string{
		"a raw key":   strings.Repeat("0123456789abcdef", 4),
		"a PEM block": pem,
	} {
		t.Run(name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, `"#secret:push-team-key"`, `"`+value+`"`, 1)
			_, err := push.ParseAppProfile([]byte(input), profileScope())
			want := strict.Errors{{Path: "$.apns.key", Problem: config.InlineKey}}
			if got := refusals(t, err); !slices.Equal(got, want) {
				t.Errorf("got %v, want %v", got, want)
			}
			if strings.Contains(err.Error(), value) || strings.Contains(err.Error(), "AAAA") {
				t.Error("the refusal repeats the key")
			}
		})
	}
}

func TestAppProfileRefusals(t *testing.T) {
	tests := []struct {
		name     string
		old, new string
		want     strict.Errors
	}{
		{"a version this reader doesn't take", `"v": 1`, `"v": 2`,
			strict.Errors{{Path: "$.v", Problem: push.UnsupportedVersion}}},
		{"an ID that isn't an app's name", `"id": "sample"`, `"id": "A sample"`,
			strict.Errors{{Path: "$.id", Problem: config.BadAppName}}},
		{"an ID with a dot", `"id": "sample"`, `"id": "sample.app"`,
			strict.Errors{{Path: "$.id", Problem: config.BadAppName}}},
		{"an ID longer than an app's name", `"id": "sample"`, `"id": "` + strings.Repeat("s", 33) + `"`,
			strict.Errors{{Path: "$.id", Problem: config.BadAppName}}},
		{"no ID", `"id": "sample",`, ``, strict.Errors{{Path: "$.id", Problem: push.Missing}}},
		{"a path where a secret's name goes", `"#secret:push-team-key"`, `"/run/secrets/team.p8"`,
			strict.Errors{{Path: "$.apns.key", Problem: config.BadSecret}}},
		{"a secret the instance doesn't name", `"#secret:push-team-key"`, `"#secret:another-key"`,
			strict.Errors{{Path: "$.apns.key", Problem: config.UnknownSecret}}},
		{"no team key", `,
  "key": "#secret:push-team-key"`, ``, strict.Errors{{Path: "$.apns.key", Problem: push.Missing}}},
		{"a topic that isn't a bundle ID", `"topic": "org.example.sample"`, `"topic": "sample"`,
			strict.Errors{{Path: "$.apns.topic", Problem: push.BadTopic}}},
		{"a wake's topic for the app's", `"topic": "org.example.sample"`, `"topic": "org.example.sample.voip"`,
			strict.Errors{{Path: "$.apns.topic", Problem: push.BadTopic}}},
		{"no topic", `"topic": "org.example.sample", `, ``,
			strict.Errors{{Path: "$.apns.topic", Problem: push.Missing}}},
		{"an environment APNs doesn't have", `"environment": "production"`, `"environment": "sandbox"`,
			strict.Errors{{Path: "$.apns.environment", Problem: push.BadEnvironment}}},
		{"no environment", `"environment": "production", `, ``,
			strict.Errors{{Path: "$.apns.environment", Problem: push.Missing}}},
		{"a team that isn't one of Apple's IDs", `"team": "ABCDE12345"`, `"team": "abcde12345"`,
			strict.Errors{{Path: "$.apns.team", Problem: push.BadAppleID}}},
		{"no key ID", `"keyID": "FGHIJ67890",`, ``, strict.Errors{{Path: "$.apns.keyID", Problem: push.Missing}}},
		{"no template set", `"templates": "@push/sample.json",`, ``,
			strict.Errors{{Path: "$.templates", Problem: push.Missing}}},
		{"no flags", `,
 "flags": [{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]`, ``,
			strict.Errors{{Path: "$.flags", Problem: push.Missing}}},
		{"a bit that isn't one bit", `"bit": 2`, `"bit": 3`,
			strict.Errors{{Path: "$.flags[1].bit", Problem: push.BadFlagBit}}},
		{"a bit given twice", `"bit": 2`, `"bit": 1`,
			strict.Errors{{Path: "$.flags[1].bit", Problem: push.Repeated}}},
		{"a flag given twice", `"name": "note"`, `"name": "call"`,
			strict.Errors{{Path: "$.flags[1].name", Problem: push.Repeated}}},
		{"limits that break their rules", `"bit": 2}]`, `"bit": 2}],
 "limits": {"buckets": [], "classes": [{"class": "note", "buckets": ["pass.none"]}]}`,
			strict.Errors{{Path: "$.limits.classes[0].buckets[0]", Problem: push.UnknownBucket}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, test.old, test.new, 1)
			if input == sampleProfile {
				t.Fatal("the change matched nothing")
			}
			_, err := push.ParseAppProfile([]byte(input), profileScope())
			if got := refusals(t, err); !slices.Equal(got, test.want) {
				t.Errorf("got %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestAProfileServesTheTemplatesItsFlagsAllow(t *testing.T) {
	set := sampleTemplates(t)
	tests := []struct {
		name  string
		flags string
		want  []string
	}{
		{"both flags", `[{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]`, []string{"call", "note"}},
		{"one flag", `[{"name": "note", "bit": 2}]`, []string{"note"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, `[{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]`,
				test.flags, 1)
			profile, err := push.ParseAppProfile([]byte(input), profileScope())
			if err != nil {
				t.Fatal(err)
			}
			pushes, err := profile.Pushes(set)
			if err != nil {
				t.Fatal(err)
			}
			var names []string
			for _, template := range pushes.Templates {
				names = append(names, template.Name)
			}
			if !slices.Equal(names, test.want) {
				t.Errorf("served %v, want %v", names, test.want)
			}
			if !reflect.DeepEqual(pushes.Limits, set.Limits) {
				t.Errorf("limits %+v, want the set's", pushes.Limits)
			}
		})
	}
}

func TestAProfilesOwnLimitsReplaceTheSets(t *testing.T) {
	input := strings.Replace(sampleProfile, `"bit": 2}]`, `"bit": 2}],
 "limits": {"buckets": [{"name": "device.all", "scope": "device", "burst": 2, "refill": 2, "per": "1h"}],
  "classes": [{"class": "call", "buckets": ["device.all"]}, {"class": "note", "buckets": ["device.all"]}]}`, 1)
	profile, err := push.ParseAppProfile([]byte(input), profileScope())
	if err != nil {
		t.Fatal(err)
	}
	pushes, err := profile.Pushes(sampleTemplates(t))
	if err != nil {
		t.Fatal(err)
	}
	want := push.ClassLimits{
		Buckets: []push.Bucket{{Name: "device.all", Scope: push.ScopeDevice, Burst: 2, Refill: 2, Per: span(time.Hour)}},
		Classes: []push.ClassLimit{{Class: "call", Buckets: []string{"device.all"}},
			{Class: "note", Buckets: []string{"device.all"}}},
	}
	if !reflect.DeepEqual(pushes.Limits, want) {
		t.Errorf("limits %+v\nwant %+v", pushes.Limits, want)
	}
}

func TestAProfileThatDoesntFitItsSetIsRefused(t *testing.T) {
	tests := []struct {
		name     string
		old, new string
		want     strict.Errors
	}{
		{"a flag no template needs", `{"name": "note", "bit": 2}`, `{"name": "note", "bit": 2}, {"name": "memo", "bit": 4}`,
			strict.Errors{{Path: "$.flags[2].name", Problem: push.UnusedFlag}}},
		{"limits that leave a class it serves unpaced", `"bit": 2}]`, `"bit": 2}],
 "limits": {"buckets": [{"name": "device.all", "scope": "device", "burst": 2, "refill": 2, "per": "1h"}],
  "classes": [{"class": "note", "buckets": ["device.all"]}]}`,
			strict.Errors{{Path: "$.limits.classes", Problem: push.UnlimitedClass}}},
		{"limits for a class no template has", `"bit": 2}]`, `"bit": 2}],
 "limits": {"buckets": [{"name": "device.all", "scope": "device", "burst": 2, "refill": 2, "per": "1h"}],
  "classes": [{"class": "call", "buckets": ["device.all"]}, {"class": "note", "buckets": ["device.all"]},
   {"class": "memo", "buckets": ["device.all"]}]}`,
			strict.Errors{{Path: "$.limits.classes[2].class", Problem: push.UnknownClass}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, test.old, test.new, 1)
			if input == sampleProfile {
				t.Fatal("the change matched nothing")
			}
			profile, err := push.ParseAppProfile([]byte(input), profileScope())
			if err != nil {
				t.Fatal(err)
			}
			_, err = profile.Pushes(sampleTemplates(t))
			if got := refusals(t, err); !slices.Equal(got, test.want) {
				t.Errorf("got %v\nwant %v", got, test.want)
			}
		})
	}
}

// offNote turns the sample set's note off until an app turns it on.
const offNote = `"mutableContent": true, "off": true`

func TestAnOffTemplateIsServedOnlyWhenTheProfileTurnsItOn(t *testing.T) {
	set, err := push.ParseTemplateSet([]byte(strings.Replace(sampleSet, `"mutableContent": true`, offNote, 1)))
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name, turnOn string
		want         []string
	}{
		{"left off", ``, []string{"call"}},
		{"turned on", `,
 "turnOn": ["note"]`, []string{"call", "note"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, `"bit": 2}]`, `"bit": 2}]`+test.turnOn, 1)
			profile, err := push.ParseAppProfile([]byte(input), profileScope())
			if err != nil {
				t.Fatal(err)
			}
			pushes, err := profile.Pushes(set)
			if err != nil {
				t.Fatal(err)
			}
			var names []string
			for _, template := range pushes.Templates {
				names = append(names, template.Name)
			}
			if !slices.Equal(names, test.want) {
				t.Errorf("served %v, want %v", names, test.want)
			}
		})
	}
}

func TestTurningOnWhatIsntOffIsRefused(t *testing.T) {
	set, err := push.ParseTemplateSet([]byte(strings.Replace(sampleSet, `"mutableContent": true`, offNote, 1)))
	if err != nil {
		t.Fatal(err)
	}
	const bothFlags = `[{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]`
	tests := []struct {
		name, flags, turnOn string
		want                strict.Errors
	}{
		{"a template the set doesn't have", bothFlags, `["memo"]`,
			strict.Errors{{Path: "$.turnOn[0]", Problem: push.UnknownTemplate}}},
		{"a template already on", bothFlags, `["call"]`, strict.Errors{{Path: "$.turnOn[0]", Problem: push.NotOff}}},
		{"a template none of the profile's flags lets a sender use", `[{"name": "call", "bit": 1}]`, `["note"]`,
			strict.Errors{{Path: "$.turnOn[0]", Problem: push.UnflaggedTemplate}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleProfile, bothFlags, test.flags+`,
 "turnOn": `+test.turnOn, 1)
			profile, err := push.ParseAppProfile([]byte(input), profileScope())
			if err != nil {
				t.Fatal(err)
			}
			_, err = profile.Pushes(set)
			if got := refusals(t, err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestATemplateTurnedOnTwiceIsRefused(t *testing.T) {
	input := strings.Replace(sampleProfile, `"bit": 2}]`, `"bit": 2}],
 "turnOn": ["note", "note"]`, 1)
	_, err := push.ParseAppProfile([]byte(input), profileScope())
	want := strict.Errors{{Path: "$.turnOn[1]", Problem: push.Repeated}}
	if got := refusals(t, err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}
