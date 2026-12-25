package detect_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// links is a screen of links: with an http or https scheme, bare domains ending in com or org, endings spelled out in
// English or Hindi, and a listed host; example.org is the app's own host, which isn't found.
const links = `{"v": 1, "detectors": [{"id": "links", "type": "links", "class": "contact", "schemes": ["https", "http"],
  "tlds": ["tlds"], "spelledForms": ["dots.en", "dots.hi"], "hosts": ["hosts"], "allowedHosts": ["example.org"]}],
"lists": {"tlds": ["com", "org"], "dots.en": ["dot com", "dot org"], "dots.hi": ["डॉट कॉम"],
  "hosts": ["go.example.com"]}}`

// A links detector finds links with a listed scheme up to the end of their host, bare domains whose ending is on a TLD
// list or whose host is listed, and endings spelled out after a word; never the hosts it allows, nor those under them.
func TestLinks(t *testing.T) {
	tests := []struct {
		name, document, text string
		want                 []string
	}{
		{"a link with a scheme, up to its host's end", links, "see https://example.com/page",
			[]string{"links/contact @4-23"}},
		{"a scheme in capitals", links, "HTTPS://EXAMPLE.COM", []string{"links/contact @0-19"}},
		{"a bare domain inside a link is part of it", links, "http://www.example.com",
			[]string{"links/contact @0-22"}},
		{"an unlisted scheme's link is a bare domain", links, "ftp://example.com", []string{"links/contact @6-17"}},
		{"a scheme only as a whole word", links, "xhttps://example.com", []string{"links/contact @9-20"}},
		{"a bare domain", links, "visit example.com today", []string{"links/contact @6-17"}},
		{"a bare domain under it", links, "visit www.shop.example.com", []string{"links/contact @6-26"}},
		{"labels with hyphens and digits", links, "visit my-shop2.example.com", []string{"links/contact @6-26"}},
		{"labels in any script", links, "visit उदाहरण.com", []string{"links/contact @6-28"}},
		{"a trailing dot isn't the host's", links, "example.com.", []string{"links/contact @0-11"}},
		{"an ending alone isn't a domain", links, "dot com and .com and com", nil},
		{"two dots in a row end a host", links, "example..com", nil},
		{"the allowed host with a scheme", links, "https://example.org/page", nil},
		{"the allowed host and one under it", links, "example.org and www.example.org", nil},
		{"the allowed host's look-alike", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "tlds": ["t"], "allowedHosts": ["shop.example.org"]}], "lists": {"t": ["org"]}}`,
			"shop.example.org and myshop.example.org", []string{"l/c @21-39"}},
		{"a listed host", links, "go.example.com/abc", []string{"links/contact @0-14"}},
		{"an ending spelled out", links, "visit example dot com", []string{"links/contact @6-21"}},
		{"an ending spelled out in brackets", links, "example [DOT] org", []string{"links/contact @0-17"}},
		{"an ending spelled out in Hindi", links, "example डॉट कॉम", []string{"links/contact @0-27"}},
		{"a spelled-out ending isn't checked against the allowed hosts", links, "example dot org",
			[]string{"links/contact @0-15"}},
		{"a spelled-out ending needs a word before it", links, "dot com", nil},
		{"an ending not on the list", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "tlds": ["t"]}], "lists": {"t": ["com"]}}`, "visit example.org", nil},
		{"a listed host whatever its ending, with or without labels before it", `{"v": 1, "detectors": [{"id": "l",
  "type": "links", "class": "c", "hosts": ["h"]}], "lists": {"h": ["example.com"]}}`,
			"example.com and www.example.com", []string{"l/c @0-11", "l/c @16-31"}},
		{"an ending of two labels", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "tlds": ["t"]}], "lists": {"t": ["co.test"]}}`, "example.co.test and co.test", []string{"l/c @0-15"}},
		{"a form whose key is absent isn't looked for", `{"v": 1, "detectors": [{"id": "l", "type": "links",
  "class": "c"}]}`, "https://example.com example.com example dot com", nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := describe(mustRead(t, test.document).Find(nil, detect.Field{Text: test.text}).Findings)
			if !slices.Equal(got, test.want) {
				t.Errorf("Find(%+q) = %q, want %q", test.text, got, test.want)
			}
		})
	}
}

// A reserved names detector finds a listed name as whole words in order, with only separators between them.
func TestReservedNames(t *testing.T) {
	reserved := `{"v": 1, "detectors": [{"id": "reserved", "type": "reservedNames", "class": "reserved-name",
  "lists": ["names"]}], "lists": {"names": ["help desk", "support"]}}`
	tests := []struct {
		name, text string
		want       []string
	}{
		{"a name of two words, folded, with spaces between", "The Help  Desk", []string{"reserved/reserved-name @4-14"}},
		{"a name of one word", "ask support", []string{"reserved/reserved-name @4-11"}},
		{"not a whole word", "supporter", nil},
		{"not in order", "desk help", nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := describe(mustRead(t, reserved).Find(nil, detect.Field{Text: test.text}).Findings)
			if !slices.Equal(got, test.want) {
				t.Errorf("Find(%+q) = %q, want %q", test.text, got, test.want)
			}
		})
	}
}
