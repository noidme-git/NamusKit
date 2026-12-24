package ws

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math"
	"unicode/utf8"
)

// opcode is a frame's opcode, as RFC 6455 section 5.2 numbers them.
type opcode byte

const (
	opContinuation opcode = 0x0
	opText         opcode = 0x1
	opBinary       opcode = 0x2
	opClose        opcode = 0x8
	opPing         opcode = 0x9
	opPong         opcode = 0xA
)

// maxControlPayload is the most a control frame carries.
const maxControlPayload = 125

// frameHeader is a frame's header as it comes off the wire.
type frameHeader struct {
	fin    bool
	rsv    byte
	opcode opcode
	masked bool
	length uint64
	mask   [4]byte
}

// next reads frames until a data message is whole, and returns it.
func (c *Conn) next() (Kind, []byte, error) {
	if err := c.endedWith(); err != nil {
		return 0, nil, err
	}
	var kind Kind // the kind of the message whose frames are coming; zero before its first
	var message []byte
	for {
		h, err := c.readHeader()
		if err != nil {
			return 0, nil, c.lost(err)
		}
		if refused := c.refuses(h, kind != 0); refused != 0 {
			return 0, nil, c.fail(refused)
		}
		if h.opcode >= opClose {
			payload, err := c.appendPayload(h, nil)
			if err != nil {
				return 0, nil, c.lost(err)
			}
			if end := c.control(h.opcode, payload); end != nil {
				return 0, nil, end
			}
			continue
		}
		if h.opcode != opContinuation {
			kind = Kind(h.opcode)
		}
		// The limit is checked on the header, so a message over it is refused before a byte of its payload is
		// read, and nothing read grows past the limit.
		if h.length > uint64(c.opts.MaxMessage-int64(len(message))) {
			return 0, nil, c.fail(MessageTooBig)
		}
		if message, err = c.appendPayload(h, message); err != nil {
			return 0, nil, c.lost(err)
		}
		if h.fin {
			if kind == Text && !utf8.Valid(message) {
				return 0, nil, c.fail(InvalidData)
			}
			return kind, message, nil
		}
	}
}

// refuses returns the code a frame fails the connection with, or zero when RFC 6455 allows it here.
func (c *Conn) refuses(h frameHeader, inMessage bool) Code {
	switch {
	case h.rsv != 0, h.masked != (c.role == roleServer), h.length > math.MaxInt64:
		return ProtocolError
	case h.opcode >= opClose:
		if h.opcode > opPong || !h.fin || h.length > maxControlPayload {
			return ProtocolError
		}
	case h.opcode == opContinuation:
		if !inMessage {
			return ProtocolError
		}
	case h.opcode > opBinary, inMessage:
		return ProtocolError
	}
	return 0
}

// readHeader reads a frame's header.
func (c *Conn) readHeader() (frameHeader, error) {
	var head [2]byte
	if _, err := io.ReadFull(c.reader, head[:]); err != nil {
		return frameHeader{}, err
	}
	h := frameHeader{fin: head[0]&0x80 != 0, rsv: head[0] >> 4 & 0x7, opcode: opcode(head[0] & 0xF),
		masked: head[1]&0x80 != 0, length: uint64(head[1] & 0x7F)}
	switch h.length {
	case 126:
		var extended [2]byte
		if _, err := io.ReadFull(c.reader, extended[:]); err != nil {
			return frameHeader{}, err
		}
		h.length = uint64(binary.BigEndian.Uint16(extended[:]))
	case 127:
		var extended [8]byte
		if _, err := io.ReadFull(c.reader, extended[:]); err != nil {
			return frameHeader{}, err
		}
		h.length = binary.BigEndian.Uint64(extended[:])
	}
	if h.masked {
		if _, err := io.ReadFull(c.reader, h.mask[:]); err != nil {
			return frameHeader{}, err
		}
	}
	return h, nil
}

// payloadChunk is the most of a frame's payload read at a time. The memory a frame takes grows with what arrives, a
// chunk at a time, never with what its header claims: a peer that claims a long frame and sends little of it costs
// the reader little.
const payloadChunk = 16 << 10

// appendPayload reads a frame's payload a chunk at a time, unmasks it, and appends it to message. The room it takes
// grows as the bytes arrive, at most doubling each time, and never past the end of the frame its header gives.
func (c *Conn) appendPayload(h frameHeader, message []byte) ([]byte, error) {
	start := len(message)
	for remaining := int(h.length); remaining > 0; {
		chunk, have := min(remaining, payloadChunk), len(message)
		if cap(message)-have < chunk {
			grown := make([]byte, have, min(have+remaining, max(2*cap(message), have+chunk)))
			message = grown[:copy(grown, message)]
		}
		message = message[:have+chunk]
		if _, err := io.ReadFull(c.reader, message[have:]); err != nil {
			return nil, err
		}
		remaining -= chunk
	}
	if h.masked {
		for index := range message[start:] {
			message[start+index] ^= h.mask[index%4]
		}
	}
	return message, nil
}

// control acts on a control frame, and returns why the connection ended if the frame ended it.
func (c *Conn) control(op opcode, payload []byte) error {
	switch op {
	case opPing:
		if err := c.send(opPong, payload); err != nil && !errors.Is(err, ErrClosing) {
			return err
		}
	case opPong:
		c.pong(payload)
	case opClose:
		peer, refused := readClose(payload)
		if refused != 0 {
			return c.fail(refused)
		}
		if c.markCloseSent() {
			echo := closePayload(peer.Code, "")
			c.within(c.opts.Clock.After(c.opts.CloseWait), peer, func() error { return c.send(opClose, echo) })
		}
		return c.drop(peer)
	}
	return nil
}

// readClose reads a close frame's payload, or returns the code it fails the connection with.
func readClose(payload []byte) (CloseError, Code) {
	switch {
	case len(payload) == 0:
		return CloseError{Code: NoStatus}, 0
	case len(payload) == 1:
		return CloseError{}, ProtocolError
	}
	code := Code(binary.BigEndian.Uint16(payload))
	reason := payload[2:]
	switch {
	case !code.sendable():
		return CloseError{}, ProtocolError
	case !utf8.Valid(reason):
		return CloseError{}, InvalidData
	}
	return CloseError{Code: code, Reason: string(reason)}, 0
}

// closePayload is a close frame's payload: the code and the reason, or nothing for NoStatus.
func closePayload(code Code, reason string) []byte {
	if code == NoStatus {
		return nil
	}
	return append(binary.BigEndian.AppendUint16(nil, uint16(code)), reason...)
}

// sendable reports whether a close frame may carry the code: those RFC 6455 and its registry define for frames,
// and those kept for libraries and applications.
func (code Code) sendable() bool {
	return code >= 1000 && code <= 1003 || code >= 1007 && code <= 1014 || code >= 3000 && code <= 4999
}

// fail fails the connection with a code: it sends a close with the code, waiting at most the close wait, then
// drops the connection without waiting for the peer's close, and returns why the connection ended.
func (c *Conn) fail(code Code) error {
	cause := CloseError{Code: code}
	if c.markCloseSent() {
		payload := closePayload(code, "")
		c.within(c.opts.Clock.After(c.opts.CloseWait), cause, func() error { return c.send(opClose, payload) })
	}
	return c.drop(cause)
}

// send writes one frame, when the frames before it are written. Once a close is on its way, only that close may
// follow; anything else is refused with ErrClosing.
func (c *Conn) send(op opcode, payload []byte) error {
	select {
	case c.writing <- struct{}{}:
	case <-c.ended:
		return c.endedWith()
	}
	defer func() { <-c.writing }()
	c.state.Lock()
	closing, cause := c.closeSent, c.cause
	c.state.Unlock()
	switch {
	case cause != nil:
		return cause
	case closing && op != opClose:
		return ErrClosing
	}
	frame, err := c.frame(op, payload)
	if err != nil {
		return err
	}
	if _, err := c.netConn.Write(frame); err != nil {
		return c.lost(err)
	}
	return nil
}

// frame lays out one final frame: its header, then its payload, masked when this end is a client.
func (c *Conn) frame(op opcode, payload []byte) ([]byte, error) {
	first := 0x80 | byte(op)
	var maskBit byte
	if c.role == roleClient {
		maskBit = 0x80
	}
	frame := make([]byte, 0, 14+len(payload))
	switch length := len(payload); {
	case length < 126:
		frame = append(frame, first, maskBit|byte(length))
	case length <= math.MaxUint16:
		frame = binary.BigEndian.AppendUint16(append(frame, first, maskBit|126), uint16(length))
	default:
		frame = binary.BigEndian.AppendUint64(append(frame, first, maskBit|127), uint64(length))
	}
	if c.role == roleServer {
		return append(frame, payload...), nil
	}
	var key [4]byte
	if _, err := io.ReadFull(c.random, key[:]); err != nil {
		return nil, fmt.Errorf("ws: making a masking key: %w", err)
	}
	frame = append(frame, key[:]...)
	for index, b := range payload {
		frame = append(frame, b^key[index%4])
	}
	return frame, nil
}
