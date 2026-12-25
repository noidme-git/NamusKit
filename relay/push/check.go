package push

import (
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// maxName is the longest name of a template, class, flag, bucket or value's key, in bytes.
const maxName = 64

// checker collects a file's refusals, within the bounds a strict.Collector keeps, as every relay file's are.
type checker struct {
	refusals strict.Collector
}

// refuse records a problem at a JSON path, unless the refusals are full.
func (c *checker) refuse(path string, problem strict.Problem) {
	c.refusals.Refuse(path, problem)
}

// required refuses an empty value with Missing, and reports whether it was given.
func (c *checker) required(path, value string) bool {
	if value == "" {
		c.refuse(path, Missing)
	}
	return value != ""
}

// name refuses an empty value with Missing, and one that isn't a name as isName takes one with BadName.
func (c *checker) name(path, value string) {
	if c.required(path, value) && !isName(value) {
		c.refuse(path, BadName)
	}
}

// unique refuses with Repeated a value given before, and reports whether it's new. An empty value is neither.
func (c *checker) unique(path, value string, before []string) bool {
	if value == "" {
		return false
	}
	if slices.Contains(before, value) {
		c.refuse(path, Repeated)
		return false
	}
	return true
}

// item is the JSON path step of an array's item.
func item(index int) string {
	return "[" + strconv.Itoa(index) + "]"
}

// isName reports whether text is a name a template set or a profile gives its templates, classes, flags, buckets
// and values' keys: a lower-case ASCII letter, then lower-case letters, digits, ".", "_" and "-", 64 bytes at most.
// The app's own name, the profile's ID, is an app's name instead, as config.IsAppName takes one.
func isName(text string) bool {
	if text == "" || len(text) > maxName || text[0] < 'a' || text[0] > 'z' {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '.' || c == '_' || c == '-') {
			return false
		}
	}
	return true
}

// isID reports whether text is 1 to most bytes of ASCII letters, digits, ".", "_" and "-": an ID or a key that can
// stand in a header or a payload as it is.
func isID(text string, most int) bool {
	if text == "" || len(text) > most {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '.' || c == '_' || c == '-') {
			return false
		}
	}
	return true
}
