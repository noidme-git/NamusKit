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
// doesn't take the ",string" tag option. It reads each value as encoding/json decodes it into what v already holds:
// where a field that takes any value, or such an element of a slice within its length, holds a pointer that isn't
// nil, the value is read strictly as what that pointer points to. A map's values, which encoding/json makes new, and
// a field that takes any value and holds no such pointer take any value. Bytes are base64 text, as encoding/json
// writes them. A type that decodes itself (a json.Unmarshaler or an encoding.TextUnmarshaler) is given its value, and
// a refusal from it is reported at that value's path: with the Problem it returns, or else as ValueRefused, since its
// own words may repeat the value. A type that reads its value with Decode returns an Errors, and each of its refusals
// is reported at its own path under the value's.
//
// It reads a map's keys as encoding/json does too, each refused at its own path: an integer of the key type's size, as
// a number value is; text the key type's own decoder takes, as a value that decodes itself is; or any text for a
// string. A map whose keys are of another type is WrongType, even with no keys, and a key the map would hold as one it
// holds already is DuplicateKey: an integer given twice, however it's written (1 and 01), or two texts the key type's
// own decoder reads as one key.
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
// error is an Errors listing its refusals, and v is unchanged, and so is what its fields point to: it decodes into a
// copy of v whose pointers, maps and slices, in the fields encoding/json sets, are copies too, and stores that copy
// in v only when nothing was refused. So the fields the document doesn't give keep equal values, their pointers, maps
// and slices as copies, and the fields encoding/json never sets, unexported or tagged "-", keep what they hold. The one
// exception is a pointer to an unexported embedded struct, which reflect can't replace with a copy: encoding/json
// writes into the struct it points to, even when it then refuses the document. Options add the caller's own rules to
// strict's.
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
	walk := newDecoder(data, nil, map[reflect.Type]map[string]field{}, options, &refusals)
	if walk.value(target.Type().Elem(), target.Elem()) {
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
	unshare(decoded.Elem(), map[shared]reflect.Value{})
	final := json.NewDecoder(bytes.NewReader(data))
	final.DisallowUnknownFields()
	if err := final.Decode(decoded.Interface()); err != nil {
		return Errors{{Path: "$", Problem: ValueRefused}}
	}
	target.Elem().Set(decoded.Elem())
	return nil
}

// shared names a pointer, a map or a slice a value holds: by its type and where it points, and a slice by its length
// too, so that one held in two places, or in itself, is copied once.
type shared struct {
	t      reflect.Type
	at     uintptr
	length int
}

// unshare gives v, an addressable copy of a value, copies of its own of the pointers, maps and slices it holds in the
// fields encoding/json may set, at any depth, so that decoding into v writes into nothing the value it was copied from
// holds. copies holds what it has copied. A field encoding/json never sets keeps what it holds: one tagged "-", and an
// unexported one, which reflect can't set either. So does the pointer to an unexported embedded struct, which reflect
// can't set, though encoding/json sets the exported fields of what it points to when it isn't nil.
func unshare(v reflect.Value, copies map[shared]reflect.Value) {
	switch v.Kind() {
	case reflect.Struct:
		for index := range v.NumField() {
			described, field := v.Type().Field(index), v.Field(index)
			if isLeftOut(described) {
				continue
			}
			// An unexported embedded struct can't be set, but encoding/json sets its exported fields.
			if field.CanSet() || described.Anonymous && field.Kind() == reflect.Struct {
				unshare(field, copies)
			}
		}
	case reflect.Array:
		for index := range v.Len() {
			unshare(v.Index(index), copies)
		}
	case reflect.Interface:
		if !v.IsNil() {
			held := reflect.New(v.Elem().Type()).Elem()
			held.Set(v.Elem())
			unshare(held, copies)
			v.Set(held)
		}
	case reflect.Pointer, reflect.Map, reflect.Slice:
		if !v.IsNil() {
			v.Set(copied(v, copies))
		}
	}
}

// copied is a copy of v, a pointer, a map or a slice, that holds nothing v holds: a pointer to an unshared copy of
// v's value; a map of v's entries, whose values encoding/json replaces rather than writes into; or a slice of unshared
// copies of v's elements, with no room after them, where encoding/json would write.
func copied(v reflect.Value, copies map[shared]reflect.Value) reflect.Value {
	key := shared{t: v.Type(), at: v.Pointer()}
	if v.Kind() == reflect.Slice {
		key.length = v.Len()
	}
	if c, found := copies[key]; found {
		return c
	}
	var c reflect.Value
	switch v.Kind() {
	case reflect.Pointer:
		c = reflect.New(v.Type().Elem())
		copies[key] = c
		c.Elem().Set(v.Elem())
		unshare(c.Elem(), copies)
	case reflect.Map:
		c = reflect.MakeMapWithSize(v.Type(), v.Len())
		copies[key] = c
		for entries := v.MapRange(); entries.Next(); {
			c.SetMapIndex(entries.Key(), entries.Value())
		}
	default:
		c = reflect.MakeSlice(v.Type(), v.Len(), v.Len())
		copies[key] = c
		reflect.Copy(c, v)
		for index := range c.Len() {
			unshare(c.Index(index), copies)
		}
	}
	return c
}
