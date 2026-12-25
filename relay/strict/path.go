package strict

import (
	"strconv"
	"strings"
	"unicode/utf8"
)

// longestKeyInPath is how many bytes a path writes of one key, after its dot or between its quotes: a longer key is
// cut to the characters that fit, and an ellipsis, so one step stays short whatever the key's letters.
const longestKeyInPath = 64

// elision stands in a path for the steps it leaves out.
const elision = "…"

// longestStep is how many bytes one step of a path takes at most: a quoted key cut to longestKeyInPath bytes, with
// its escaped ellipsis, its quotes and its brackets. With it, a path's first step and its last always fit in
// LongestPath.
const longestStep = len(`[""]`) + longestKeyInPath + len(`\u2026`)

// render writes a path as JSONPath, within LongestPath bytes: $ for the document, .key for a plain word, ["key"]
// quoted in ASCII for any other key, [?] for a key the caller's rules refused, and [index] for an array's value.
func render(path []step) string {
	steps := make([]string, len(path))
	for index, s := range path {
		switch {
		case !s.isKey:
			steps[index] = "[" + strconv.Itoa(s.index) + "]"
		case s.isWithheld:
			steps[index] = "[?]"
		case isWord(s.key):
			steps[index] = "." + s.key
		default:
			steps[index] = "[" + quoted(s.key) + "]"
		}
	}
	return fitted(steps)
}

// isWord reports whether a key is a plain word a path can give after a dot: ASCII letters, digits and underscores,
// not starting with a digit, and not long.
func isWord(key string) bool {
	if key == "" || len(key) > longestKeyInPath || key[0] >= '0' && key[0] <= '9' {
		return false
	}
	for _, c := range []byte(key) {
		if !isWordByte(c) {
			return false
		}
	}
	return true
}

// isWordByte reports whether c may be part of a plain word: an ASCII letter, a digit or an underscore.
func isWordByte(c byte) bool {
	return c == '_' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}

// quoted writes a key in quotes, in ASCII, as strconv.QuoteToASCII does: whole when its text between the quotes takes
// at most longestKeyInPath bytes, or else its first characters that fit and an escaped ellipsis. It reads no more of
// the key than it writes, however long the key is.
func quoted(key string) string {
	var b strings.Builder
	var character []byte
	b.WriteByte('"')
	for rest := key; rest != ""; {
		_, size := utf8.DecodeRuneInString(rest)
		character = strconv.AppendQuoteToASCII(character[:0], rest[:size])
		if text := character[1 : len(character)-1]; b.Len()-1+len(text) <= longestKeyInPath {
			b.Write(text)
			rest = rest[size:]
			continue
		}
		b.WriteString(`\u2026`)
		break
	}
	b.WriteByte('"')
	return b.String()
}

// fitted joins a path's steps after its $, within LongestPath bytes: all of them when they fit, or else the first, …,
// and as many of the last as fit. A … already at the start of those stands for steps the new one leaves out too.
func fitted(steps []string) string {
	length := len("$")
	for _, s := range steps {
		length += len(s)
	}
	if length <= LongestPath {
		return "$" + strings.Join(steps, "")
	}
	room := LongestPath - len("$") - len(steps[0]) - len(elision)
	last := len(steps)
	for last > 1 && len(steps[last-1]) <= room {
		room -= len(steps[last-1])
		last--
	}
	if last < len(steps) && steps[last] == elision {
		last++
	}
	return "$" + steps[0] + elision + strings.Join(steps[last:], "")
}

// stepsOf splits a path given as text, as an Error gives one, into its steps after the $: .word, [index], [?],
// ["key"], and the … of a path already fitted. Text that is none of these is taken a character at a time, and a step
// longer than longestStep is cut to it, so fitted keeps any text within LongestPath.
func stepsOf(path string) []string {
	var steps []string
	for rest := strings.TrimPrefix(path, "$"); rest != ""; {
		size := stepSize(rest)
		s := rest[:size]
		if len(s) > longestStep {
			end := longestStep - len(elision)
			for !utf8.RuneStart(s[end]) {
				end--
			}
			s = s[:end] + elision
		}
		steps = append(steps, s)
		rest = rest[size:]
	}
	return steps
}

// stepSize is how many bytes the step that rest starts with takes.
func stepSize(rest string) int {
	switch {
	case strings.HasPrefix(rest, elision):
		return len(elision)
	case rest[0] == '.':
		size := 1
		for size < len(rest) && isWordByte(rest[size]) {
			size++
		}
		return size
	case strings.HasPrefix(rest, `["`):
		if key, err := strconv.QuotedPrefix(rest[1:]); err == nil && strings.HasPrefix(rest[1+len(key):], "]") {
			return len(`[]`) + len(key)
		}
	case rest[0] == '[':
		if end := strings.IndexByte(rest, ']'); end > 0 {
			return end + 1
		}
	}
	_, size := utf8.DecodeRuneInString(rest)
	return size
}
