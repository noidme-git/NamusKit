package strict

import (
	"cmp"
	"reflect"
	"slices"
	"strings"
)

// field is one key a struct type may take, as encoding/json finds it: its name, its type, where it is in the struct
// as reflect's FieldByIndex finds it, how deeply it's embedded and whether a json tag names it.
type field struct {
	name     string
	t        reflect.Type
	index    []int
	depth    int
	isTagged bool
}

// embedded is a struct whose fields a struct type takes as its own: its type, and where it is in that struct.
type embedded struct {
	t     reflect.Type
	index []int
}

// structKeys finds the keys a struct type takes, and each one's field, as encoding/json does. It reads the json tags,
// skipping "-", and steps into embedded structs, shallowest first. Where two fields share a name, the shallower
// wins, then the tagged one, and when neither wins, encoding/json takes neither.
func structKeys(t reflect.Type) map[string]field {
	var found []field
	visited := map[reflect.Type]bool{}
	for level, depth := []embedded{{t: t}}, 0; len(level) > 0; depth++ {
		var next []embedded
		for _, outer := range level {
			if visited[outer.t] {
				continue
			}
			visited[outer.t] = true
			for index := range outer.t.NumField() {
				f := outer.t.Field(index)
				if isLeftOut(f) {
					continue
				}
				at := append(slices.Clip(outer.index), index)
				name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
				if f.Anonymous {
					inner := f.Type
					if inner.Kind() == reflect.Pointer {
						inner = inner.Elem()
					}
					if name == "" && inner.Kind() == reflect.Struct {
						next = append(next, embedded{t: inner, index: at})
						continue
					}
				}
				if !f.IsExported() {
					continue
				}
				found = append(found, field{name: cmp.Or(name, f.Name), t: f.Type, index: at, depth: depth,
					isTagged: name != ""})
			}
		}
		level = next
	}
	byName := map[string][]field{}
	for _, f := range found {
		byName[f.name] = append(byName[f.name], f)
	}
	keys := map[string]field{}
	for name, candidates := range byName {
		slices.SortStableFunc(candidates, func(a, b field) int {
			if a.depth != b.depth {
				return cmp.Compare(a.depth, b.depth)
			}
			if a.isTagged != b.isTagged && a.isTagged {
				return -1
			}
			if a.isTagged != b.isTagged {
				return 1
			}
			return 0
		})
		if len(candidates) > 1 && candidates[0].depth == candidates[1].depth &&
			candidates[0].isTagged == candidates[1].isTagged {
			continue
		}
		keys[name] = candidates[0]
	}
	return keys
}

// isLeftOut reports whether encoding/json leaves a struct field out of every document, reading and writing: its json
// tag is "-". The tag "-," names a key "-" instead.
func isLeftOut(f reflect.StructField) bool {
	return f.Tag.Get("json") == "-"
}
