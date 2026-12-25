package cases

import "strings"

// The prefixes of the case IDs the relay's own modules make. Each module opens its cases under its own prefix, and a
// case from outside, such as a report, whose ID a reporter's device picks, takes none: whoever could work out an ID a
// module will make could otherwise open a case under it first and take its ticket number, which the module's case
// then can't have. So the program's intake refuses a report whose ID begins with one (IsReservedID).
const (
	// DraftIDPrefix begins the ID of each case a ticket draft opens, one the relay's own services write
	// (contract.TicketDraft), as intake takes it.
	DraftIDPrefix = "draft:"
	// RightsIDPrefix begins the ID of each case a data-rights request opens (package rights).
	RightsIDPrefix = "rights/"
)

// IsReservedID reports whether id begins with one of the prefixes the relay's own modules make their cases' IDs
// with, DraftIDPrefix or RightsIDPrefix, compared byte for byte: an ID no case from outside takes.
func IsReservedID(id string) bool {
	return strings.HasPrefix(id, DraftIDPrefix) || strings.HasPrefix(id, RightsIDPrefix)
}
