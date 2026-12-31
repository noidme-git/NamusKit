package watchstore

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// record is one line of the store's journal: the watch put under a key, with its pace; with no watch, the pace alone
// of the watch kept under the key, as when it alerted; or, with neither, the key's watch deleted.
type record struct {
	Owner string      `json:"owner"`
	ID    string      `json:"id"`
	Watch *stored     `json:"watch"`
	Pace  *storedPace `json:"pace,omitempty"`
}

// storedPace is a watch's pace as the journal keeps it (watch.Pace): its fields are watch.Pace's, in their order, so
// the two convert into each other.
type storedPace struct {
	Since time.Time `json:"since"`
	Last  time.Time `json:"last"`
}

// stored is a watch as the journal keeps it: whole, each field as it was put, so its keys are the file's and not the
// Go names'. Its fields are watch.Watch's, in their order, so the two convert into each other, and a field added to
// one and not the other stops the conversion compiling.
type stored struct {
	Cells          []string      `json:"cells"`
	Topics         []string      `json:"topics"`
	LabelNamespace string        `json:"labelNamespace"`
	Labels         []string      `json:"labels"`
	Kinds          []nostr.Kind  `json:"kinds"`
	QuietPeriod    time.Duration `json:"quietPeriod"`
	Pass           []byte        `json:"pass"`
	Expires        time.Time     `json:"expires"`
}
