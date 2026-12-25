package bloblife

import (
	"cmp"
	"iter"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/bans"
)

// Delete decides on owner's delete of the blob (BUD-12), owner a key the request's auth proved: it returns record
// without that owner, so a blob several keys uploaded stays for the others, and Retain's Effects for what's left,
// which delete the blob as Unowned once no owner is left, unless a ticket holds it or it's quarantined; then it stays,
// served to no one, until nothing holds it. Once no owner is left, its Effects purge its copies either way. A key
// the ban list bans now is refused with BannedKey, as it is everywhere, whether or not it owns the blob, and a key
// that doesn't own the blob with NotOwner; either way record comes back as it was.
func (l *Lifecycle) Delete(record Record, owner string) (Record, Effects, error) {
	if _, banned := l.bans().Match(bans.Key, owner, l.now()); banned {
		return record, Effects{}, BannedKey
	}
	if !slices.Contains(record.Owners, owner) {
		return record, Effects{}, NotOwner
	}
	record.Owners = removed(record.Owners, owner)
	effects := l.Retain(record)
	effects.Purge = effects.Purge || len(record.Owners) == 0
	return record, effects, nil
}

// Takedown decides on a moderator's takedown of the blob, as the relay's moderation orders one through the server's
// control socket (contract.BlobRemover): its Effects delete it at once, as TakenDown, and purge its copies, whoever
// owns it and whatever holds it, since the takedown's plan has kept what its case needs. A takedown of no blob, as
// one run again after the blob went, has no effects.
func (l *Lifecycle) Takedown(record Record) Effects {
	if record.none() {
		return Effects{}
	}
	return removing(TakenDown)
}

// List returns the records of records that owner owns, newest first, and of blobs uploaded at one time, in the order
// of their hashes, for the server's list of an owner's blobs (BUD-02).
func List(records iter.Seq[Record], owner string) []Record {
	var owned []Record
	for record := range records {
		if slices.Contains(record.Owners, owner) {
			owned = append(owned, record)
		}
	}
	slices.SortFunc(owned, func(a, b Record) int {
		return cmp.Or(b.Stored.Compare(a.Stored), strings.Compare(a.Blob.Hash, b.Blob.Hash))
	})
	return owned
}
