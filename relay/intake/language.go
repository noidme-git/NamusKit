package intake

import (
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/intake/internal/grapheme"
)

// pickLanguage is the tag offered holds for the first of preferred it has one for, and offered's first when it has
// none, as the kits pick a catalogue's language. A preferred tag is read with an underscore as a hyphen, and tags are
// compared ignoring the case of ASCII letters only. Each preferred tag is looked up as RFC 4647 does: the whole tag,
// then with its last part dropped, one part at a time, so zh-Hans-CN finds zh-Hans before zh; failing that, the tag
// offered that shares the most of its first parts is picked, at least the first, the earliest offered on a tie, but
// never one in another script: when both tags name a script (scriptOf), a tag whose script differs is passed over, so
// a person whose languages are zh-Hans-CN then en gets en, not zh-Hant.
//
// offered holds language tags (isLanguageTag), at least one.
func pickLanguage(offered, preferred []string) string {
	tags := make([][]string, len(offered))
	for index, tag := range offered {
		tags[index] = strings.Split(lowerASCII(tag), "-")
	}
	for _, wanted := range preferred {
		parts := preferenceParts(wanted)
		for lookup := parts; len(lookup) > 0; lookup = lookup[:len(lookup)-1] {
			if exact := slices.IndexFunc(tags, func(tag []string) bool { return slices.Equal(tag, lookup) }); exact >= 0 {
				return offered[exact]
			}
		}
		wantedScript, namesScript := scriptOf(parts)
		most, near := 0, -1
		for index, tag := range tags {
			if script, isNamed := scriptOf(tag); namesScript && isNamed && script != wantedScript {
				continue
			}
			shared := 0
			for shared < len(tag) && shared < len(parts) && tag[shared] == parts[shared] {
				shared++
			}
			if shared > most {
				most, near = shared, index
			}
		}
		if near >= 0 {
			return offered[near]
		}
	}
	return offered[0]
}

// scriptOf is the script a language tag's parts name, as the kits read one: their second part when it's 4 ASCII
// letters, such as hans in zh-hans-cn; and whether they name one.
func scriptOf(parts []string) (string, bool) {
	if len(parts) < 2 || len(parts[1]) != 4 {
		return "", false
	}
	for _, c := range []byte(parts[1]) {
		if (c < 'a' || c > 'z') && (c < 'A' || c > 'Z') {
			return "", false
		}
	}
	return parts[1], true
}

// preferenceParts are a preferred language tag's parts, as the kits read one: split at each hyphen or underscore
// that is a character of its own, so one a combining mark joins splits nothing, with ASCII capitals made small.
func preferenceParts(tag string) []string {
	parts := []string{""}
	for character := range grapheme.Clusters(tag) {
		if character == "-" || character == "_" {
			parts = append(parts, "")
			continue
		}
		parts[len(parts)-1] += lowerASCII(character)
	}
	return parts
}

// isLanguageTag reports whether tag is parts of 1 to 8 ASCII letters or digits, joined by hyphens, as every
// language tag is.
func isLanguageTag(tag string) bool {
	for _, part := range strings.Split(tag, "-") {
		if len(part) < 1 || len(part) > 8 {
			return false
		}
		for _, c := range []byte(part) {
			if (c < 'a' || c > 'z') && (c < 'A' || c > 'Z') && (c < '0' || c > '9') {
				return false
			}
		}
	}
	return true
}

// lowerASCII is text with its ASCII capitals made small, and every other character as it is.
func lowerASCII(text string) string {
	lower := []byte(text)
	for index, c := range lower {
		if c >= 'A' && c <= 'Z' {
			lower[index] = c + 'a' - 'A'
		}
	}
	return string(lower)
}
