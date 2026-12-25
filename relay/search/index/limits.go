package index

// Limits bound what an Index holds, from the search relay's profile, so it stays within the memory its operator
// gives it. Each is required: the index has no default of its own, since what fits is the operator's box to say.
type Limits struct {
	// Docs is the most documents the index holds at once. Put refuses a document at an address that holds none while
	// the index holds as many (Full); a newer version at an address it holds takes the older's place, so it's never
	// refused for room. A search relay that rebuilds its index at start refuses to start when a rebuild meets it. At
	// least 1.
	Docs int `json:"docs"`
	// Tombstones is the most tombstones the index keeps: what it remembers of documents it doesn't hold, so they
	// aren't taken again. A tombstone is an address's newest version, kept once the address's document goes or when
	// the index took none there, or a key's request to delete an event the index doesn't hold, kept until the event
	// comes and is refused, when the event's version takes its place; so a deletion by ID costs one tombstone. Past
	// the limit, the index forgets the oldest first, the one made or renewed longest ago, and a version or an event
	// that a forgotten tombstone kept out is taken if it's given again. What evictions name is no tombstone, and no
	// limit bounds it: it's kept for good, as Evict says. At least 1.
	Tombstones int `json:"tombstones"`
	// Postings is the most postings one query may scan: its cost cap. At least 1.
	Postings int `json:"postings"`
}

// keepable reports whether an index can keep the limits: each at least 1, so one left out of a profile, which reads
// as 0, is refused rather than read as no limit.
func (l Limits) keepable() bool {
	return l.Docs >= 1 && l.Tombstones >= 1 && l.Postings >= 1
}
