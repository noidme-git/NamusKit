package nostr

// Kind is what an event is, as a number from 0 to 65,535 (NIP-01).
type Kind int

// largestKind is the largest kind there is: NIP-01's kinds run from 0 to 65,535.
const largestKind Kind = 65535

// isValid reports whether the kind is one NIP-01 has.
func (k Kind) isValid() bool {
	return k >= 0 && k <= largestKind
}
