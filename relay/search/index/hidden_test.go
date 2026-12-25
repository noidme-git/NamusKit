package index_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestASoldListingStaysButIsHiddenUntilAQueryIncludesIt(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill", []string{"status", "active"}, []string{"t", "tools"}))
	w.put(listing(2, "drill", []string{"status", "sold"}, []string{"t", "tools"}))
	w.put(listing(3, "drill", []string{"t", "tools"}))
	tools := nostr.Filter{Tags: map[string][]string{"t": {"tools"}}}
	check(t, w, []filterTest{
		{"hidden by default", text("drill"), []int{1, 3}},
		{"shown with include:sold", text("drill include:sold"), []int{1, 2, 3}},
		{"including a status no listing hides", text("drill include:reserved"), []int{1, 3}},
		{"hidden from a query of conditions alone", tools, []int{1, 3}},
		{"shown to one that includes it", with(tools, "include:sold"), []int{1, 2, 3}},
	})
}
