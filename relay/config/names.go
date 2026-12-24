package config

import "strings"

// The longest plain name, in bytes.
const longestName = 64

// IsName reports whether text is a plain name, as a file the relay reads gives one: 1 to 64 ASCII letters, digits,
// ".", "_" and "-", starting with a letter or a digit, so it can't name a hidden file, read as an option, or climb
// out of a folder it names. An instance's name and its apps' names are plain names, and so is a secret's name in
// "#secret:name".
func IsName(text string) bool {
	if text == "" || len(text) > longestName || !isAlphanumeric(text[0]) {
		return false
	}
	for _, c := range []byte(text) {
		if !isAlphanumeric(c) && c != '.' && c != '_' && c != '-' {
			return false
		}
	}
	return true
}

// IsRelativePath reports whether text is a relative path the relay reads beside a file that names it: plain names
// joined by single slashes, with none at either end, so it stays inside that file's folder. A profile's path in an
// instance file is one, and so is a list file's path in "@lists/name".
func IsRelativePath(text string) bool {
	for element := range strings.SplitSeq(text, "/") {
		if !IsName(element) {
			return false
		}
	}
	return true
}

// isAlphanumeric reports whether a byte is an ASCII letter or digit.
func isAlphanumeric(c byte) bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}
