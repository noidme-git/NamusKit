package intake

// EvidenceLimits are how much evidence an intake takes with one report (SR6): at most Pieces pieces of every kind,
// and at most Bytes bytes in all, counted as the evidence holds them: a message's ID and its proof, as its base64
// decodes, a photo's ID, and a link's address. A report past either is refused with TooMuchEvidence. Intake bounds
// it, as a mailbox opens one wrap at a time and bounds only the wrap's size. A limit left at zero is its default.
type EvidenceLimits struct {
	// Pieces is how many pieces of evidence a report may bring; DefaultMostEvidence when zero.
	Pieces int
	// Bytes is how many bytes a report's evidence may hold in all; DefaultMostEvidenceBytes when zero.
	Bytes int
}

// The evidence limits' defaults.
const (
	// DefaultMostEvidence is 10 pieces of evidence, as many as the kits let a report carry.
	DefaultMostEvidence = 10
	// DefaultMostEvidenceBytes is 64 KiB.
	DefaultMostEvidenceBytes = 64 << 10
)

// withDefaults is the limits with each left at zero made its default.
func (l EvidenceLimits) withDefaults() EvidenceLimits {
	if l.Pieces == 0 {
		l.Pieces = DefaultMostEvidence
	}
	if l.Bytes == 0 {
		l.Bytes = DefaultMostEvidenceBytes
	}
	return l
}

// admits reports whether evidence is within the limits, which hold their defaults.
func (l EvidenceLimits) admits(evidence []Evidence) bool {
	if len(evidence) > l.Pieces {
		return false
	}
	held := 0
	for _, piece := range evidence {
		held += len(piece.ID) + len(piece.Proof) + len(piece.URL)
		if held > l.Bytes {
			return false
		}
	}
	return true
}
