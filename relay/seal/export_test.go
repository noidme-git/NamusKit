package seal

// SignMessage is the holder's BIP-340 signature of message, of any length, for the tests that check it against
// BIP-340's vectors, whose messages aren't event IDs. The holder signs only event IDs itself.
func SignMessage(holder *LocalHolder, message []byte) ([]byte, error) {
	return holder.signMessage(message)
}
