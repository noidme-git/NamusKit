package pushenv

// SealedFor is a sealed request of id whose answer seals under answerKey, as a vector gives them: the vectors' check
// opens their answers with it, since a request's own answer key comes only from sealing it.
func SealedFor(id RequestID, answerKey [32]byte) Sealed {
	return Sealed{ID: id, answerKey: answerKey}
}
