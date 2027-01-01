package config_test

import (
	"encoding/json"
	"errors"
	"net"
	"path"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// rawRule is a rule's fields as encoding/json reads them into plain types: the text the document gave each.
type rawRule struct {
	Past     *string      `json:"past"`
	MaxBytes *json.Number `json:"maxBytes"`
	Allow    *string      `json:"allow"`
	Key      *string      `json:"key"`
}

// rawProfile is a profile's rules, as rawRule reads them.
type rawProfile struct {
	Rules []rawRule `json:"rules"`
}

// FuzzValues reads any profile, with the keys testkit.PlantKeys plants in it, as a loader that refuses inline keys
// reads one, and holds config to what it promises: a refusal within strict's bounds that repeats no key
// (testkit.CheckRefusal); a refused profile stores nothing; a profile the plain reader takes is refused with
// InlineKey alone, and then exactly when one of its keys, strings or numbers holds a key's shape
// (testkit.JSONRead.HoldsKey); a duration it takes is a whole number of seconds or more, written with no sign, space
// or leading zero, that reads back the same written in seconds; a size it takes is the number its document wrote, in
// its one spelling; a reference names one of the profile's sets, or the file at that path inside the profile's folder,
// never outside it or hidden; and a secret names itself, never a path. Its seeds hold every profile a unit table
// refuses.
func FuzzValues(f *testing.F) {
	// Beside the unit tables' refusals: every field at its edge, and text that just misses each shape, all taken;
	// each key's marker in every place a profile holds text; and the word bearer where it is no word of its own.
	testkit.CheckSeeds(f, f.Name(),
		[]byte(`{"v":1,"rules":[{"past":"106751d","maxBytes":9223372036854775807,"allow":"@lists/numbers_en-1",`+
			`"key":"#secret:`+strings.Repeat("k", 64)+`"},{"past":"0s","maxBytes":0,"allow":"@a"}],`+
			`"words":{"hex":"`+strings.Repeat("0f", 31)+`0","nostr":"nsec1qpzry","pem":"----BEGIN",`+
			`"token":"Bearer 0123456789abcde"},"extra":{"n":`+strings.Repeat("9", 63)+`}}`),
		[]byte(`{"v":1,"rules":[{"allow":"@$KEY","key":"#secret:$NSEC","past":"$PEM"}],"words":{"$KEY":"$BEARER"},`+
			`"extra":["$NSEC",{"$PEM":"x$BEARER"}]}`),
		[]byte(`{"v":1,"words":{"a":"xbearer 0123456789abcdefghij","b":"bearerbearer 0123456789abcdefghij",`+
			`"c":"1bearer 0123456789abcdefghij","d":"\u0062earer\t0123456789abcdefghij"}}`),
	)
	f.Fuzz(func(t *testing.T, doc []byte) {
		planted := testkit.PlantKeys(doc)
		var got profile
		err := strict.DecodeFile(planted, &got, config.RefuseInlineKeys())
		testkit.CheckRefusal(t, err)
		checkInlineKeys(t, planted, err)
		if err != nil {
			if !reflect.DeepEqual(got, profile{}) {
				t.Errorf("a refused profile stored %+v", got)
			}
			return
		}
		var raw rawProfile
		if err := json.Unmarshal(planted, &raw); err != nil || len(raw.Rules) != len(got.Rules) {
			t.Fatalf("encoding/json reads %d rules of the %d taken: %v", len(raw.Rules), len(got.Rules), err)
		}
		for index, rule := range got.Rules {
			checkRule(t, rule, raw.Rules[index])
		}
	})
}

// checkInlineKeys checks that the reader that refuses inline keys refuses a profile the plain reader takes exactly
// when one of its keys, strings or numbers, read with encoding/json, holds a key's shape, and then with InlineKey
// alone.
func checkInlineKeys(t *testing.T, doc []byte, err error) {
	t.Helper()
	var plain profile
	if strict.DecodeFile(doc, &plain) != nil {
		return
	}
	isShaped := testkit.ReadJSON(doc).HoldsKey()
	refusals, _ := errors.AsType[strict.Errors](err)
	switch {
	case isShaped && err == nil:
		t.Errorf("took a profile that holds a key's shape")
	case !isShaped && err != nil:
		t.Errorf("refused a profile that holds no key's shape: %v", err)
	case slices.ContainsFunc(refusals, func(refusal strict.Error) bool {
		return refusal.Problem != config.InlineKey && refusal.Problem != strict.TooManyRefusals
	}):
		t.Errorf("refused a profile the plain reader takes for more than its inline keys: %v", err)
	}
}

// checkRule checks a rule a profile took against the text its document gave each field.
func checkRule(t *testing.T, got rule, raw rawRule) {
	t.Helper()
	if raw.Past != nil {
		past := time.Duration(got.Past)
		var again config.Duration
		inSeconds := strconv.FormatInt(int64(past/time.Second), 10) + "s"
		if !regexp.MustCompile(`^(0|[1-9][0-9]*)[smhd]$`).MatchString(*raw.Past) || past < 0 ||
			past%time.Second != 0 || again.UnmarshalText([]byte(inSeconds)) != nil || again != got.Past {
			t.Errorf("took the duration %q as %v", *raw.Past, past)
		}
	}
	if raw.MaxBytes != nil && strconv.FormatInt(int64(got.MaxBytes), 10) != raw.MaxBytes.String() {
		t.Errorf("took the size %s as %d", raw.MaxBytes, got.MaxBytes)
	}
	if raw.Allow != nil {
		const profileFile = "profiles/policy.json"
		name, isRef := strings.CutPrefix(*raw.Allow, "@")
		file := config.Scope{Profile: profileFile}.Resolve(got.Allow).File
		set := config.Scope{Profile: profileFile, Sets: []string{name}}.Resolve(got.Allow).Set
		isHidden := slices.ContainsFunc(strings.Split(name, "/"), func(element string) bool {
			return strings.HasPrefix(element, ".")
		})
		if !isRef || set != name || file != "profiles/"+name || isHidden {
			t.Errorf("took the reference %q to the set %q or the file %q", *raw.Allow, set, file)
		}
	}
	if raw.Key != nil {
		name, isSecret := strings.CutPrefix(*raw.Key, "#secret:")
		file, err := config.Scope{Secrets: map[string]string{name: "/run/relay/secret"}}.SecretPath(got.Key)
		if !isSecret || err != nil || file != "/run/relay/secret" || strings.ContainsAny(name, `/\`) ||
			name == "." || name == ".." {
			t.Errorf("took the secret %q, which names %q (%v)", *raw.Key, file, err)
		}
	}
}

// FuzzNames gives config's name rules any text, and the texts either side of its first NUL byte, which no name
// holds, and holds each rule to its own words, read as regular expressions and with path's rules: a plain name and
// an app's name are of the characters each allows, within its length; a relative path is plain names between single
// slashes, which joined to a folder names a file inside it; an absolute path is "/" and then names between single
// slashes, none "." or "..", with no control character; a hostname is lower-case DNS labels within DNS's lengths,
// the last not all digits; an origin is "https://", a hostname, and a port or none; a URL a program sends to goes over
// TLS or to the machine itself (isSentSafely); and two absolute paths overlap exactly when one is the other or one of
// its parents, as path.Dir finds them. Its seeds hold every text a unit table refuses.
func FuzzNames(f *testing.F) {
	// Beside the unit tables' refusals, the longest of each that a rule takes.
	testkit.CheckSeeds(f, f.Name(),
		[]byte("k"+strings.Repeat("0", 63)),
		[]byte("a"+strings.Repeat("0", 31)),
		[]byte(strings.Repeat("k", 64)+"/"+strings.Repeat("k", 64)),
		[]byte(strings.Repeat(strings.Repeat("a", 63)+".", 3)+strings.Repeat("a", 61)),
		[]byte("/"+strings.Repeat("a/", 40)+"a\x00/"+strings.Repeat("a/", 40)+"a"),
		[]byte("https://"+strings.Repeat(strings.Repeat("a", 63)+".", 3)+strings.Repeat("a", 61)+":65535"),
	)
	name := regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$`)
	appName := regexp.MustCompile(`^[a-z][a-z0-9-]{0,31}$`)
	relativePath := regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]{0,63}(/[A-Za-z0-9][A-Za-z0-9._-]{0,63})*$`)
	labels := regexp.MustCompile(`^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$`)
	fieldName := regexp.MustCompile("^[A-Za-z0-9!#$%&'*+.^_`|~-]+$")
	lastAllDigits := regexp.MustCompile(`(^|\.)[0-9]+$`)
	isHostname := func(text string) bool {
		return len(text) <= 253 && labels.MatchString(text) && !lastAllDigits.MatchString(text)
	}
	origin := regexp.MustCompile(`^https://([^:]*)(?::([1-9][0-9]*))?$`)
	isOrigin := func(text string) bool {
		parts := origin.FindStringSubmatch(text)
		return parts != nil && isHostname(parts[1]) &&
			(len(parts[2]) < 5 || len(parts[2]) == 5 && parts[2] <= "65535") // of one length, digits order as numbers do
	}
	f.Fuzz(func(t *testing.T, input []byte) {
		text := string(input)
		rules := []struct {
			rule      string
			got, want bool
		}{
			{"IsName", config.IsName(text), name.MatchString(text)},
			{"IsAppName", config.IsAppName(text), appName.MatchString(text)},
			{"IsRelativePath", config.IsRelativePath(text), relativePath.MatchString(text)},
			{"IsAbsolutePath", config.IsAbsolutePath(text), isAbsolute(text)},
			{"IsHostname", config.IsHostname(text), isHostname(text)},
			{"IsFieldName", config.IsFieldName(text), fieldName.MatchString(text)},
			{"IsOrigin", config.IsOrigin(text), isOrigin(text)},
		}
		for _, each := range rules {
			if each.got != each.want {
				t.Errorf("%s(%q) = %v, want %v", each.rule, text, each.got, each.want)
			}
		}
		if config.IsServiceURL(text) && !isSentSafely(text) {
			t.Errorf("IsServiceURL took %q", text)
		}
		if config.IsRelativePath(text) && path.Join("/srv/relay", text) != "/srv/relay/"+text {
			t.Errorf("the relative path %q names %q outside its folder", text, path.Join("/srv/relay", text))
		}
		if a, b, isPair := strings.Cut(text, "\x00"); isPair && config.IsAbsolutePath(a) && config.IsAbsolutePath(b) {
			if got, want := config.Overlaps(a, b), holds(a, b) || holds(b, a); got != want {
				t.Errorf("Overlaps(%q, %q) = %v, want %v", a, b, got, want)
			}
		}
	})
}

// isAbsolute reads IsAbsolutePath's words element by element: "/" and then names between single slashes, none "."
// or "..", with no ASCII control character anywhere.
func isAbsolute(text string) bool {
	elements, isAbsolute := strings.CutPrefix(text, "/")
	if !isAbsolute || strings.ContainsFunc(text, func(r rune) bool { return r < 0x20 || r == 0x7f }) {
		return false
	}
	for element := range strings.SplitSeq(elements, "/") {
		if element == "" || element == "." || element == ".." {
			return false
		}
	}
	return true
}

// isSentSafely reads IsServiceURL's words over the parts RFC 3986's own expression finds in a URL (appendix B): the
// scheme is https, or http with a host that's a loopback address, as package net reads one; there is a host, and no
// user or fragment. It doesn't say which texts are URLs, so it holds for every one the rule takes, and more.
func isSentSafely(text string) bool {
	parts := regexp.MustCompile(`^(?:([^:/?#]+):)?(?://([^/?#]*))?[^?#]*(?:\?[^#]*)?(#(?s:.*))?$`).FindStringSubmatch(text)
	if parts == nil || strings.Contains(parts[2], "@") || parts[3] != "" {
		return false
	}
	host := regexp.MustCompile(`:[0-9]*$`).ReplaceAllString(parts[2], "")
	switch strings.ToLower(parts[1]) {
	case "https":
		return host != ""
	case "http":
		address, _, _ := strings.Cut(strings.Trim(host, "[]"), "%") // an IPv6 address's zone
		return net.ParseIP(address).IsLoopback()
	}
	return false
}

// holds reports whether folder is file, or one of the folders path.Dir finds above it.
func holds(folder, file string) bool {
	for at := file; ; at = path.Dir(at) {
		if at == folder {
			return true
		}
		if at == path.Dir(at) {
			return false
		}
	}
}
