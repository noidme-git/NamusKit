package seal

import (
	"encoding/binary"
	"math/bits"
)

// ChaCha20 as RFC 8439, section 2.4, gives it, written here because Go's standard library keeps its own copy
// internal. It adds, rotates and XORs 32-bit words only, so it takes the same time whatever the key.

// chacha20 XORs data, in place, with ChaCha20's key stream for key and nonce, from block 0, as NIP-44 uses it. It
// takes no more than 2^32 blocks of 64 bytes, far beyond any text NIP-44 carries.
func chacha20(key *[32]byte, nonce *[12]byte, data []byte) {
	// The first four words of every block's state are "expand 32-byte k".
	state := [16]uint32{0x61707865, 0x3320646e, 0x79622d32, 0x6b206574}
	for index := range 8 {
		state[4+index] = binary.LittleEndian.Uint32(key[4*index:])
	}
	for index := range 3 {
		state[13+index] = binary.LittleEndian.Uint32(nonce[4*index:])
	}
	var block [64]byte
	for offset := 0; offset < len(data); offset += len(block) {
		chachaBlock(&state, &block)
		for index := range min(len(block), len(data)-offset) {
			data[offset+index] ^= block[index]
		}
		state[12]++
	}
	clear(block[:])
	clear(state[:])
}

// chachaBlock writes the 64 bytes of key stream state gives: twenty rounds, then the state added back.
func chachaBlock(state *[16]uint32, block *[64]byte) {
	working := *state
	for range 10 {
		quarterRound(&working, 0, 4, 8, 12)
		quarterRound(&working, 1, 5, 9, 13)
		quarterRound(&working, 2, 6, 10, 14)
		quarterRound(&working, 3, 7, 11, 15)
		quarterRound(&working, 0, 5, 10, 15)
		quarterRound(&working, 1, 6, 11, 12)
		quarterRound(&working, 2, 7, 8, 13)
		quarterRound(&working, 3, 4, 9, 14)
	}
	for index, word := range working {
		binary.LittleEndian.PutUint32(block[4*index:], word+state[index])
	}
}

// quarterRound is ChaCha's quarter round on four words of the state.
func quarterRound(x *[16]uint32, a, b, c, d int) {
	x[a] += x[b]
	x[d] = bits.RotateLeft32(x[d]^x[a], 16)
	x[c] += x[d]
	x[b] = bits.RotateLeft32(x[b]^x[c], 12)
	x[a] += x[b]
	x[d] = bits.RotateLeft32(x[d]^x[a], 8)
	x[c] += x[d]
	x[b] = bits.RotateLeft32(x[b]^x[c], 7)
}
