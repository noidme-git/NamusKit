package blob_test

import (
	"errors"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// However many rules a list of namespaces or a namespace's rules break, their refusals keep strict's bounds:
// MaximumRefusals of them, and then TooManyRefusals at the place of the next.
func TestRefusalsKeepStrictsBounds(t *testing.T) {
	const count = 1000
	tests := []struct {
		name    string
		refuse  func() error
		at      func(index int) string
		problem strict.Problem
	}{
		{"namespaces, each with a bad name", func() error {
			list := make([]blob.Namespace[profile], count)
			for index := range list {
				number := strconv.Itoa(index)
				list[index] = blob.Namespace[profile]{Name: "Bad", Hosts: []string{"host" + number + ".example.org"},
					Store: "/srv/blobs/" + number}
			}
			_, err := blob.NewNamespaces(list)
			return err
		}, func(index int) string { return "$[" + strconv.Itoa(index) + "].name" }, config.BadAppName},
		{"rules with a thousand types the server doesn't take", func() error {
			rules := jpegOnly()
			rules.Types = make([]blob.Type, count)
			for index := range rules.Types {
				rules.Types[index] = "image/heic"
			}
			return rules.Validate()
		}, func(index int) string { return "$.types[" + strconv.Itoa(index) + "]" }, blob.BadType},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var want strict.Errors
			for index := range strict.MaximumRefusals {
				want = append(want, strict.Error{Path: tc.at(index), Problem: tc.problem})
			}
			want = append(want, strict.Error{Path: tc.at(strict.MaximumRefusals), Problem: strict.TooManyRefusals})
			var got strict.Errors
			if err := tc.refuse(); !errors.As(err, &got) || !equalErrors(got, want) {
				t.Fatalf("got %d refusals, %v; want %v", len(got), err, want)
			}
		})
	}
}
