package testkit

import (
	"bytes"
	"encoding/json"
	"io"
	"regexp"
	"slices"
	"strings"
)

// JSONRead is what encoding/json's tokens show of a document, read with nothing of strict's, as a fuzz test's oracle
// reads what a strict reader took: whether it's one JSON value with nothing after it, whether an object anywhere
// gives one key twice, how deep its arrays and objects nest, and every key, string and number it holds as text, after
// JSON's escapes, in the order it gives them. Of a document that isn't JSON, it shows what came before the fault.
type JSONRead struct {
	// IsOneValue is whether the document is one JSON value with nothing after it.
	IsOneValue bool
	// HasDuplicateKey is whether an object anywhere in it gives one key twice.
	HasDuplicateKey bool
	// Depth is how deep its arrays and objects nest: 0 for a value alone, 1 for an array or object of them.
	Depth int
	// Texts are its keys, strings and numbers, as text.
	Texts []string
}

// ReadJSON reads doc's tokens with encoding/json, as JSONRead says.
func ReadJSON(doc []byte) JSONRead {
	decoder := json.NewDecoder(bytes.NewReader(doc))
	decoder.UseNumber()
	var read JSONRead
	if !read.value(decoder, 1) {
		return read
	}
	_, err := decoder.Token()
	read.IsOneValue = err == io.EOF
	return read
}

// value reads one value of the document at depth, the depth an array or object it starts would have, and reports
// whether it is one.
func (r *JSONRead) value(decoder *json.Decoder, depth int) bool {
	token, err := decoder.Token()
	if err != nil {
		return false
	}
	switch token := token.(type) {
	case json.Delim:
		r.Depth = max(r.Depth, depth)
		keys := map[string]bool{}
		for decoder.More() {
			if token == '{' {
				key, err := decoder.Token()
				if err != nil {
					return false
				}
				text, _ := key.(string)
				r.HasDuplicateKey = r.HasDuplicateKey || keys[text]
				keys[text] = true
				r.Texts = append(r.Texts, text)
			}
			if !r.value(decoder, depth+1) {
				return false
			}
		}
		_, err := decoder.Token()
		return err == nil
	case string:
		r.Texts = append(r.Texts, token)
	case json.Number:
		r.Texts = append(r.Texts, string(token))
	}
	return true
}

// HoldsKey reports whether one of the document's texts holds a key's shape, as config.RefuseInlineKeys's doc gives the
// shapes, apart from its code: 64 hex digits in a row; "nsec1" and a bech32 checksum's worth of bech32 characters; the
// start of a PEM block; or the word "bearer", spaces and a token of 16 or more characters, each in any case. No loader
// that refuses inline keys takes such a document, wherever the key stands in it.
func (r JSONRead) HoldsKey() bool {
	shape := regexp.MustCompile(`[0-9a-f]{64}|nsec1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{6}|-----begin|` +
		`(?:^|[^a-z])bearer[ \t]+[a-z0-9._~+/=-]{16}`)
	return slices.ContainsFunc(r.Texts, func(text string) bool { return shape.MatchString(strings.ToLower(text)) })
}
