package rules

import (
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// toolsCatalogue is a catalogue of tools, and saws among them.
const toolsCatalogue = `{"v": 1, "version": 3, "namespace": "shop", "attributes": [],
	"categories": [{"id": "tools"}, {"id": "saws", "parent": "tools"}]}`

func TestTheListingReaderReadsWhatAQuotaCountsOfAListing(t *testing.T) {
	inForce, err := catalogue.Parse([]byte(toolsCatalogue), 0)
	if err != nil {
		t.Fatal(err)
	}
	published := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	publishedAt := []string{"published_at", strconv.FormatInt(published.Unix(), 10)}
	listingIn := func(tags ...[]string) nostr.Event {
		return nostr.Event{Kind: 30402, Tags: append([][]string{{"d", "saw"}}, tags...)}
	}
	for _, each := range []struct {
		name      string
		event     nostr.Event
		category  string
		published time.Time
	}{
		{"a leaf and its parent, and a published date", listingIn([]string{"t", "saws"}, []string{"t", "tools"},
			publishedAt), "saws", published},
		{"active", listingIn([]string{"t", "saws"}, []string{"t", "tools"}, []string{"status", "active"}), "saws",
			time.Time{}},
		{"sold", listingIn([]string{"t", "saws"}, []string{"t", "tools"}, []string{"status", "sold"}, publishedAt), "",
			published},
		{"closed", listingIn([]string{"t", "saws"}, []string{"t", "tools"}, []string{"status", "closed"}), "",
			time.Time{}},
		{"topics that name no leaf", listingIn([]string{"t", "tools"}), "", time.Time{}},
		{"a published date that isn't one", listingIn([]string{"t", "saws"}, []string{"t", "tools"},
			[]string{"published_at", "soon"}), "saws", time.Time{}},
	} {
		t.Run(each.name, func(t *testing.T) {
			read := listingReader(inForce)
			if got := read.Category(each.event); got != each.category {
				t.Errorf("read the category %q, want %q", got, each.category)
			}
			if got := read.Published(each.event); !got.Equal(each.published) {
				t.Errorf("read the published date %v, want %v", got, each.published)
			}
		})
	}
	t.Run("with no catalogue in force, no categories, and published dates as before", func(t *testing.T) {
		read := listingReader(nil)
		if read.Category != nil {
			t.Error("read categories with no catalogue in force")
		}
		listing := listingIn([]string{"t", "saws"}, []string{"t", "tools"}, publishedAt)
		if got := read.Published(listing); !got.Equal(published) {
			t.Errorf("read the published date %v, want %v", got, published)
		}
	})
}
