package shape

import (
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// ValueRule is what a tag's value must be: it meets every check the rule gives, and the rule gives at least one.
//
//	{"hex": 64}                                64 lowercase hex digits, as a key or an event's ID is written
//	{"int": [0, 65535]}                        an integer in decimal, from the least to the most
//	{"enum": ["sell", "buy"]}                  one of these, exactly
//	{"re": "[A-Za-z0-9_-]{1,57}"}              a whole match of an RE2 pattern
//	{"url": ["https://media.example.org/"]}    a URL in one of these folders
//	{"set": "@markets"}                        one of a set's values, or of a list file's
//	{"len": [1, 80]}                           from the least to the most code points
type ValueRule struct {
	// Hex is how many lowercase hex digits the value is, from 1.
	Hex *int `json:"hex"`
	// Int is the least and the most of an integer the value writes in decimal: digits, with a "-" before a negative
	// one, and no "+", no leading zero and no "-0", as Nostr writes numbers in tags.
	Int *[2]int64 `json:"int"`
	// Enum are the values it may be, exactly as they're written.
	Enum []string `json:"enum"`
	// Re is an RE2 pattern the whole value matches, as though it began with ^ and ended with $, whatever anchors it
	// gives of its own. RE2 reads any value in time that grows with its length, never faster.
	Re *string `json:"re"`
	// URL are the folders the value may be a URL in, which it starts with: each a URL with a scheme and a host, no
	// user, no query and no fragment, ending in a slash, so a value in it is on that server. A value with a backslash,
	// or a dot segment in its path ("." or "..", plain or in percents), is in none, since a client may resolve it out
	// of its folder.
	URL []string `json:"url"`
	// Set names the values it may be: one of the profile's sets, or a list file beside the profile with one value a
	// line, where the spaces around a value, blank lines and lines starting with "#" give none.
	Set config.Ref `json:"set"`
	// Len is the least and the most Unicode code points the value has.
	Len *[2]int `json:"len"`
}

// valueRule is a ValueRule as a tags rule checks it: the checks it gives, every one of which a value meets.
type valueRule struct {
	checks []func(value string) bool
}

// newValueRule makes the value rule given at path under the rule's options, refusing at its path each part that is
// wrong: no check at all (NoCheck), a count of hex digits below 1 (BadHex), a range whose least is above its most
// (BadRange) or a length below 0 (BadCount), an empty list (NoValues), a pattern that isn't RE2's on its own
// (BadPattern), a prefix that isn't a server's folder (BadPrefix), and a set that names nothing
// (profile.UnknownReference).
func newValueRule(o *profile.Options, path string, given ValueRule) *valueRule {
	v := &valueRule{}
	if given.Hex == nil && given.Int == nil && given.Enum == nil && given.Re == nil && given.URL == nil &&
		given.Set == (config.Ref{}) && given.Len == nil {
		o.Refuse(path, NoCheck)
	}
	if given.Hex != nil {
		digits := *given.Hex
		if digits < 1 {
			o.Refuse(path+".hex", BadHex)
		}
		v.add(func(value string) bool {
			return len(value) == digits && strings.Trim(value, "0123456789abcdef") == ""
		})
	}
	if given.Int != nil {
		least, most := given.Int[0], given.Int[1]
		if least > most {
			o.Refuse(path+".int", BadRange)
		}
		v.add(func(value string) bool {
			number, isInteger := parseInteger(value)
			return isInteger && number >= least && number <= most
		})
	}
	if given.Enum != nil {
		v.add(oneOf(o, path+".enum", given.Enum))
	}
	if given.Re != nil {
		v.add(wholeMatch(o, path+".re", *given.Re))
	}
	if given.URL != nil {
		v.add(inFolders(o, path+".url", given.URL))
	}
	if given.Set != (config.Ref{}) {
		if found, isFound := o.Reference(path+".set", given.Set); isFound {
			values := found.Values
			if found.Set == "" {
				values = listValues(found.Data)
			}
			v.add(oneOf(o, path+".set", values))
		}
	}
	if given.Len != nil {
		least, most := given.Len[0], given.Len[1]
		switch {
		case least < 0 || most < 0:
			o.Refuse(path+".len", BadCount)
		case least > most:
			o.Refuse(path+".len", BadRange)
		}
		v.add(func(value string) bool {
			length := utf8.RuneCountInString(value)
			return length >= least && length <= most
		})
	}
	return v
}

// add adds a check to the rule.
func (v *valueRule) add(check func(value string) bool) {
	v.checks = append(v.checks, check)
}

// takes reports whether value meets every check of the rule.
func (v *valueRule) takes(value string) bool {
	for _, check := range v.checks {
		if !check(value) {
			return false
		}
	}
	return true
}

// oneOf is the check that a value is one of values, at path under the rule's options. It refuses no values with
// NoValues.
func oneOf(o *profile.Options, path string, values []string) func(string) bool {
	if len(values) == 0 {
		o.Refuse(path, NoValues)
	}
	listed := make(map[string]bool, len(values))
	for _, value := range values {
		listed[value] = true
	}
	return func(value string) bool {
		return listed[value]
	}
}

// wholeMatch is the check that a whole value matches pattern, at path under the rule's options. It refuses a pattern
// RE2 doesn't read on its own with BadPattern: one that only reads once it's wrapped, such as "a)|(b", would break
// out of the wrapping's anchors.
func wholeMatch(o *profile.Options, path, pattern string) func(string) bool {
	_, alone := regexp.Compile(pattern)
	whole, wrapped := regexp.Compile(`^(?:` + pattern + `)$`)
	if alone != nil || wrapped != nil {
		o.Refuse(path, BadPattern)
		return func(string) bool { return false }
	}
	return whole.MatchString
}

// inFolders is the check that a value is a URL in one of folders, at path under the rule's options: it starts with
// one, and stays in it, with no backslash, which a browser reads as a slash, and no dot segment in its path ("." or
// "..", plain or in percents), which a client resolves away. It refuses no folders with NoValues, and each that isn't
// a server's folder at its path with BadPrefix.
func inFolders(o *profile.Options, path string, folders []string) func(string) bool {
	if len(folders) == 0 {
		o.Refuse(path, NoValues)
	}
	for index, folder := range folders {
		if !isFolder(folder) {
			o.Refuse(path+"["+strconv.Itoa(index)+"]", BadPrefix)
		}
	}
	return func(value string) bool {
		address, err := url.Parse(value)
		if err != nil || strings.Contains(value, `\`) || hasDotSegment(address.Path) {
			return false
		}
		for _, folder := range folders {
			if strings.HasPrefix(value, folder) {
				return true
			}
		}
		return false
	}
}

// isFolder reports whether prefix is a server's folder: a URL with a scheme and a host, no user, no query and no
// fragment, ending in a slash, so a value that starts with it is on that server.
func isFolder(prefix string) bool {
	address, err := url.Parse(prefix)
	return err == nil && address.Scheme != "" && address.Host != "" && address.User == nil &&
		address.Opaque == "" && !strings.ContainsAny(prefix, "?#") && strings.HasSuffix(prefix, "/")
}

// hasDotSegment reports whether a URL's path, as url.Parse decodes it, has a segment "." or "..".
func hasDotSegment(path string) bool {
	for segment := range strings.SplitSeq(path, "/") {
		if segment == "." || segment == ".." {
			return true
		}
	}
	return false
}

// parseInteger reads text as an integer in decimal, as Nostr writes numbers in tags: digits, with a "-" before a
// negative one, and no "+", no leading zero and no "-0"; false for any other text, and for one an int64 doesn't hold.
func parseInteger(text string) (int64, bool) {
	digits := strings.TrimPrefix(text, "-")
	if digits == "" || strings.Trim(digits, "0123456789") != "" ||
		digits[0] == '0' && (len(digits) > 1 || digits != text) {
		return 0, false
	}
	number, err := strconv.ParseInt(text, 10, 64)
	return number, err == nil
}

// listValues are a list file's values: its lines, without the spaces around them, leaving out blank lines and those
// starting with "#".
func listValues(data []byte) []string {
	var values []string
	for line := range strings.Lines(string(data)) {
		if value := strings.TrimSpace(line); value != "" && !strings.HasPrefix(value, "#") {
			values = append(values, value)
		}
	}
	return values
}
