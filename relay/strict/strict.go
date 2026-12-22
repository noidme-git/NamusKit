// Package strict reads JSON strictly, as a relay's files and messages must be read. Every key matches the target
// type's key exactly, and no key appears twice in one object at any depth. Every value has its field's type, and
// nothing follows the value. Left to itself, encoding/json takes a key in another case, keeps the last of two keys
// with one name, and skips a key it doesn't know, so two programs reading one document can see two different
// things. strict refuses all of these. It returns every refusal at once, each with its JSON path, and stores nothing
// unless there is none.
//
// It finds a type's keys as encoding/json does: from json tags, skipping "-", and through embedded structs. It
// doesn't take the ",string" tag option. Bytes are base64 text, as encoding/json writes them. A type that decodes
// itself (a json.Unmarshaler or an encoding.TextUnmarshaler) is given its value, and a refusal from it is
// reported at that value's path.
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
// error is an Errors listing every refusal, and v is unchanged. Fields the document doesn't give keep the values v
// had.
func Decode(data []byte, v any) error {
	return decode(data, v, false)
}

// DecodeFile reads a file (a profile, an instance file or a list) as Decode reads a value. It also refuses a file
// whose top-level object has no "v", its format's version; the caller checks which versions it reads.
func DecodeFile(data []byte, v any) error {
	return decode(data, v, true)
}

// decode walks the document against v's type, then, when nothing was refused, decodes it with encoding/json.
func decode(data []byte, v any, isFile bool) error {
	target := reflect.ValueOf(v)
	if target.Kind() != reflect.Pointer || target.IsNil() {
		return &json.InvalidUnmarshalError{Type: reflect.TypeOf(v)}
	}
	walk := newDecoder(data, nil, map[reflect.Type]map[string]reflect.Type{})
	if walk.value(target.Type().Elem()) {
		if _, err := walk.tokens.Token(); err != io.EOF {
			walk.refuse(TrailingData)
		}
		if isFile && !walk.sawVersion {
			walk.refuse(MissingVersion)
		}
	}
	if len(walk.refusals) > 0 {
		return walk.refusals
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
