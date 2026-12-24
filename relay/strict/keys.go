package strict

import (
	"cmp"
	"reflect"
	"slices"
	"strings"
)

// field is one key a struct type may take, as encoding/json finds it: its name, its type, how deeply it's embedded
// and whether a json tag names it.
type field struct {
	name     string
	t        reflect.Type
	depth    int
	isTagged bool
}

// structKeys finds the keys a struct type takes, and each one's type, as encoding/json does. It reads the json tags,
// skipping "-", and steps into embedded structs, shallowest first. Where two fields share a name, the shallower
// wins, then the tagged one, and when neither wins, encoding/json takes neither.
func structKeys(t reflect.Type) map[string]reflect.Type {
	var found []field
	visited := map[reflect.Type]bool{}
	for level, depth := []reflect.Type{t}, 0; len(level) > 0; depth++ {
		var next []reflect.Type
		for _, structType := range level {
			if visited[structType] {
				continue
			}
			visited[structType] = true
			for index := range structType.NumField() {
				f := structType.Field(index)
				if isLeftOut(f) {
					continue
				}
				name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
				if f.Anonymous {
					embedded := f.Type
					if embedded.Kind() == reflect.Pointer {
						embedded = embedded.Elem()
					}
					if name == "" && embedded.Kind() == reflect.Struct {
						next = append(next, embedded)
						continue
					}
				}
				if !f.IsExported() {
					continue
				}
				found = append(found, field{name: cmp.Or(name, f.Name), t: f.Type, depth: depth, isTagged: name != ""})
			}
		}
		level = next
	}
	byName := map[string][]field{}
	for _, f := range found {
		byName[f.name] = append(byName[f.name], f)
	}
	keys := map[string]reflect.Type{}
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
		keys[name] = candidates[0].t
	}
	return keys
}

// isLeftOut reports whether encoding/json leaves a struct field out of every document, reading and writing: its json
// tag is "-". The tag "-," names a key "-" instead.
func isLeftOut(f reflect.StructField) bool {
	return f.Tag.Get("json") == "-"
}
