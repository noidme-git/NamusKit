package detect

// Screen is a text screen read from its document: its detectors and the lists they read, checked and made ready. It
// holds no state that a screening changes, so goroutines may share one.
type Screen struct {
	maxLength, maxFindings int
}

// Read reads a screen from its document, in the kit's text screen format: one strict JSON document, every key checked
// and every value the format's. A document that breaks the format is refused with a *DocumentError: the first problem
// the kit's own reader finds, at its JSON Pointer.
func Read(document []byte) (*Screen, error) {
	doc, refusal := readDocument(document)
	if refusal != nil {
		return nil, refusal
	}
	screen, refusal := check(doc)
	if refusal != nil {
		return nil, refusal
	}
	return screen, nil
}
