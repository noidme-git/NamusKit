package follow

import (
	"fmt"
	"slices"
	"testing"
)

// numbered gives the IDs from first up to, not including, last, each a number in text.
func numbered(first, last int) []string {
	var out []string
	for n := first; n < last; n++ {
		out = append(out, fmt.Sprint(n))
	}
	return out
}

func TestTheWindowsMemoryStaysAtItsBound(t *testing.T) {
	tests := []struct {
		name       string
		size       int
		remembered []string
		held       []string
	}{
		{"three times its size of distinct IDs", 4, numbered(0, 12), numbered(8, 12)},
		{"a window of one", 1, numbered(0, 5), numbered(4, 5)},
		{"an ID remembered again takes one place", 3, []string{"a", "b", "a", "c", "d"}, []string{"b", "c", "d"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newWindow(test.size)
			for _, id := range test.remembered {
				w.remember(id)
			}
			if len(w.ids) != len(test.held) || len(w.ring) != len(test.held) {
				t.Errorf("holds %d IDs in its set and %d in its ring, want %d in each", len(w.ids), len(w.ring),
					len(test.held))
			}
			for _, id := range test.remembered {
				if got, want := w.holds(id), slices.Contains(test.held, id); got != want {
					t.Errorf("holds %q is %v, want %v", id, got, want)
				}
			}
		})
	}
}
