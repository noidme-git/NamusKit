// Package strict reads JSON strictly, as a relay's files and messages must be read. Every key matches the target
// type's key exactly, and no key appears twice in one object at any depth. Every value has its field's type, and
// nothing follows the value. Left to itself, encoding/json takes a key in another case, keeps the last of two keys
// with one name, and skips a key it doesn't know, so two programs reading one document can see two different
// things. strict refuses all of these. It returns its refusals at once, each with its JSON path, and stores nothing
// unless there is none.
//
// However many rules a document breaks, an Errors gives at most MaximumRefusals (16) refusals and then
// TooManyRefusals, and strict reads nothing past that place; and each path takes at most LongestPath (512) bytes,
// keeping its first step and as many of its last as fit. So the refusals cost a few kilobytes whatever the document,
// and so does their text. A caller that checks more of a document's values gathers its refusals with a Collector,
// which keeps the same bounds.
//
// It finds a type's keys as encoding/json does: from json tags, skipping "-", and through embedded structs. It
// doesn't take the ",string" tag option. Bytes are base64 text, as encoding/json writes them. A type that decodes
// itself (a json.Unmarshaler or an encoding.TextUnmarshaler) is given its value, and a refusal from it is
// reported at that value's path: with the Problem it returns, or else as ValueRefused, since its own words may
// repeat the value. A type that reads its value with Decode returns an Errors, and each of its refusals is reported at
// its own path under the value's.
//
// It reads a document nested 128 arrays and objects deep, as NamusKitWire's JSON reader does, and refuses one nested
// deeper with TooDeep, reading nothing past that place, so however deeply a document nests, the walk goes no deeper.
// How long a document may be is its caller's to limit.
//
// A caller adds a rule of its own with RefuseText, such as one that refuses a value shaped like a secret.
//
// Level: atom.
package strict

import (
	"bytes"
	"encoding/json"
	"io"
	"reflect"
)

// Decode reads data, one JSON value, into v, which must be a non-nil pointer. When the document breaks a rule, the
// error is an Errors listing its refusals, and v is unchanged. Fields the document doesn't give keep the values v
// had. Options add the caller's own rules to strict's.
func Decode(data []byte, v any, options ...Option) error {
	return decode(data, v, false, options)
}

// DecodeFile reads a file (a profile, an instance file or a list) as Decode reads a value. It also refuses a file
// whose top-level object has no "v", its format's version; the caller checks which versions it reads.
func DecodeFile(data []byte, v any, options ...Option) error {
	return decode(data, v, true, options)
}

// Option is a rule a caller adds to what Decode and DecodeFile refuse.
type Option struct {
	problem Problem
	match   func(text string) bool
}

// RefuseText refuses, with problem, every key, string and number whose text match reports, wherever the document
// gives it: in a field of any type, in a value any type may hold, and in a value that decodes itself, which is then
// not given it. match sees text as the document means it, after JSON's escapes. A refused key is kept out of every
// path, its own refusals' and those of the values under it, which give it as [?], so no refusal repeats it.
func RefuseText(problem Problem, match func(text string) bool) Option {
	return Option{problem: problem, match: match}
}

// decode walks the document against v's type, then, when nothing was refused, decodes it with encoding/json.
func decode(data []byte, v any, isFile bool, options []Option) error {
	target := reflect.ValueOf(v)
	if target.Kind() != reflect.Pointer || target.IsNil() {
		return &json.InvalidUnmarshalError{Type: reflect.TypeOf(v)}
	}
	var refusals Collector
	walk := newDecoder(data, nil, map[reflect.Type]map[string]reflect.Type{}, options, &refusals)
	if walk.value(target.Type().Elem()) {
		if _, err := walk.tokens.Token(); err != io.EOF {
			walk.refuse(TrailingData)
		}
		if isFile && !walk.sawVersion {
			walk.refuse(MissingVersion)
		}
	}
	if err := refusals.Err(); err != nil {
		return err
	}
	decoded := reflect.New(target.Type().Elem())
	decoded.Elem().Set(target.Elem())
	final := json.NewDecoder(bytes.NewReader(data))
	final.DisallowUnknownFields()
	if err := final.Decode(decoded.Interface()); err != nil {
		return Errors{{Path: "$", Problem: ValueRefused}}
	}
	target.Elem().Set(decoded.Elem())
	return nil
}
