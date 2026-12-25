package index

// Limits bound what an Index holds, from the search relay's profile, so it stays within the memory its operator
// gives it. Each is required: the index has no default of its own, since what fits is the operator's box to say.
type Limits struct {
	// Docs is the most documents the index holds at once. Put refuses a document at an address that holds none while
	// the index holds as many (Full); a newer version at an address it holds takes the older's place, so it's never
	// refused for room. A search relay that rebuilds its index at start refuses to start when a rebuild meets it. At
	// least 1.
	Docs int `json:"docs"`
}

// keepable reports whether an index can keep the limits: each at least 1, so one left out of a profile, which reads
// as 0, is refused rather than read as no limit.
func (l Limits) keepable() bool {
	return l.Docs >= 1
}
