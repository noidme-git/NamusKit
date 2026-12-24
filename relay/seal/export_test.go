package seal

// SignMessage is the holder's BIP-340 signature of message, of any length, for the tests that check it against
// BIP-340's vectors, whose messages aren't event IDs. The holder signs only event IDs itself.
func SignMessage(holder *LocalHolder, message []byte) ([]byte, error) {
	return holder.signMessage(message)
}

// NewConversationKey is the conversation key of 32 bytes, as NIP-44's vectors give some without the keys that agree
// them.
func NewConversationKey(key []byte) ConversationKey {
	return newConversationKey([32]byte(key))
}

// MessageKeys are the keys one payload is encrypted with: ChaCha20's key and nonce, and HMAC-SHA256's key.
func MessageKeys(key ConversationKey, nonce []byte) (chachaKey, chachaNonce, hmacKey []byte) {
	keys := key.messageKeys([32]byte(nonce))
	return keys.chachaKey[:], keys.chachaNonce[:], keys.hmacKey[:]
}

// EncodeNSec is a secret key's nsec, for the tests that read NIP-19's example: the package itself writes none.
func EncodeNSec(secretKey []byte) string {
	return bech32Encode("nsec", secretKey)
}

// KeyBytes are a conversation key's 32 bytes, for the conformance fixture, which gives each agreed key for the other
// side to check: the package itself never gives them out.
func KeyBytes(key ConversationKey) []byte {
	bytes := key.key()
	return bytes[:]
}
