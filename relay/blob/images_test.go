package blob_test

import (
	"bytes"
	"encoding/binary"
	"hash/crc32"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"io"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The images the tests check are made here, from generated pixels: no photo file is committed. Each helper returns
// a fresh slice, so a case can change its copy.

// picture is a width by height image of a gradient, so it has more than one colour to encode.
func picture(width, height int) image.Image {
	pixels := image.NewRGBA(image.Rect(0, 0, width, height))
	for y := range height {
		for x := range width {
			pixels.Set(x, y, color.RGBA{R: uint8(x * 255 / width), G: uint8(y * 255 / height), B: 128, A: 255})
		}
	}
	return pixels
}

// jpegOf encodes a width by height picture as a JPEG, as Go's encoder writes one: SOI, the tables, the frame, one
// scan and EOI, with no APPn segment.
func jpegOf(t testing.TB, width, height int) []byte {
	t.Helper()
	return encodeJPEG(t, picture(width, height))
}

// pngOf encodes a width by height picture as a PNG: IHDR, IDAT and IEND.
func pngOf(t testing.TB, width, height int) []byte {
	t.Helper()
	return encodePNG(t, picture(width, height))
}

// encodeJPEG encodes pixels as Go's encoder writes a JPEG, at quality 80.
func encodeJPEG(t testing.TB, pixels image.Image) []byte {
	t.Helper()
	var out bytes.Buffer
	if err := jpeg.Encode(&out, pixels, &jpeg.Options{Quality: 80}); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// encodePNG encodes pixels as Go's encoder writes a PNG: IHDR, PLTE and tRNS for a paletted image, IDAT and IEND.
func encodePNG(t testing.TB, pixels image.Image) []byte {
	t.Helper()
	var out bytes.Buffer
	if err := png.Encode(&out, pixels); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// segment is a JPEG marker segment: 0xFF, the marker, a length that counts itself, and the payload.
func segment(marker byte, payload []byte) []byte {
	out := []byte{0xFF, marker, 0, 0}
	binary.BigEndian.PutUint16(out[2:], uint16(len(payload)+2))
	return append(out, payload...)
}

// withSegments puts segments into a JPEG right after its SOI marker, where encoders write APPn segments.
func withSegments(data []byte, segments ...[]byte) []byte {
	out := append([]byte{}, data[:2]...)
	for _, s := range segments {
		out = append(out, s...)
	}
	return append(out, data[2:]...)
}

// beforeEnd puts a segment into a JPEG after its scan, right before its EOI marker.
func beforeEnd(data, segment []byte) []byte {
	end := len(data) - 2
	out := append(append([]byte{}, data[:end]...), segment...)
	return append(out, data[end:]...)
}

// withScans puts n scans with no data in them into a JPEG, before its EOI marker: each makes a decoder pass over the
// picture's blocks again.
func withScans(data []byte, n int) []byte {
	scan := segment(0xDA, []byte{1, 1, 0x00, 0, 63, 0}) // one component, its tables 0, coefficients 0 to 63
	for range n {
		data = beforeEnd(data, scan)
	}
	return data
}

// frameAt finds a JPEG's SOF0 segment by walking its marker segments from the start, as far as its scan.
func frameAt(t *testing.T, data []byte) int {
	t.Helper()
	for at := 2; at+4 <= len(data) && data[at] == 0xFF; {
		switch data[at+1] {
		case 0xC0:
			return at
		case 0xDA:
			t.Fatal("no frame before the scan")
		}
		at += 2 + int(binary.BigEndian.Uint16(data[at+2:]))
	}
	t.Fatal("no frame")
	return 0
}

// jpegClaiming is a small JPEG whose frame claims width by height: its header promises pixels its data never
// holds, as a decompression bomb's does.
func jpegClaiming(t *testing.T, width, height uint16) []byte {
	t.Helper()
	data := jpegOf(t, 16, 16)
	at := frameAt(t, data)
	binary.BigEndian.PutUint16(data[at+5:], height)
	binary.BigEndian.PutUint16(data[at+7:], width)
	return data
}

// chunk is a PNG chunk: its length, type, data and CRC.
func chunk(kind string, data []byte) []byte {
	out := binary.BigEndian.AppendUint32(nil, uint32(len(data)))
	out = append(append(out, kind...), data...)
	return binary.BigEndian.AppendUint32(out, crc32.ChecksumIEEE(out[4:]))
}

// ihdrEnd is where a PNG's IHDR chunk ends: the 8-byte signature, then 4 + 4 + 13 + 4 bytes of IHDR.
const ihdrEnd = 8 + 25

// withChunks puts chunks into a PNG right after its IHDR chunk.
func withChunks(data []byte, chunks ...[]byte) []byte {
	out := append([]byte{}, data[:ihdrEnd]...)
	for _, c := range chunks {
		out = append(out, c...)
	}
	return append(out, data[ihdrEnd:]...)
}

// beforeIEND puts chunks into a PNG right before its IEND chunk, the last 12 bytes.
func beforeIEND(data []byte, chunks ...[]byte) []byte {
	end := len(data) - 12
	out := append([]byte{}, data[:end]...)
	for _, c := range chunks {
		out = append(out, c...)
	}
	return append(out, data[end:]...)
}

// pictureData is the data of a PNG's one IDAT chunk, as Go's encoder writes a small picture: the chunk right after
// IHDR, ending right before IEND.
func pictureData(t *testing.T, data []byte) []byte {
	t.Helper()
	if string(data[ihdrEnd+4:ihdrEnd+8]) != "IDAT" ||
		ihdrEnd+12+int(binary.BigEndian.Uint32(data[ihdrEnd:])) != len(data)-12 {
		t.Fatal("not one IDAT chunk between IHDR and IEND")
	}
	return data[ihdrEnd+8 : len(data)-16]
}

// withPictureData is a PNG whose IDAT chunks, between IHDR and IEND, hold the parts given.
func withPictureData(data []byte, parts ...[]byte) []byte {
	out := append([]byte{}, data[:ihdrEnd]...)
	for _, part := range parts {
		out = append(out, chunk("IDAT", part)...)
	}
	return append(out, data[len(data)-12:]...)
}

// pngClaiming is a small PNG whose IHDR claims width by height, with its CRC made again so only the size is wrong.
func pngClaiming(t *testing.T, width, height uint32) []byte {
	t.Helper()
	data := pngOf(t, 16, 16)
	binary.BigEndian.PutUint32(data[16:], width)
	binary.BigEndian.PutUint32(data[20:], height)
	binary.BigEndian.PutUint32(data[29:], crc32.ChecksumIEEE(data[12:29]))
	return data
}

// heic is the start of a HEIC file: an ISO base media ftyp box with the heic brand, then a box of zeros.
func heic() []byte {
	return append([]byte("\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic"), make([]byte, 64)...)
}

// webp is the start of a lossy WebP file: a RIFF header with the WEBP form and a VP8 chunk.
func webp() []byte {
	return append([]byte("RIFF\x4c\x00\x00\x00WEBPVP8 \x40\x00\x00\x00"), make([]byte, 64)...)
}

// sealed is n bytes that look random, as a sealed file's do, the same on every run.
func sealed(t *testing.T, n int) []byte {
	t.Helper()
	out := make([]byte, n)
	if _, err := io.ReadFull(testkit.Random("sealed"), out); err != nil {
		t.Fatal(err)
	}
	return out
}

// joined is the slices one after another, in a new slice.
func joined(parts ...[]byte) []byte {
	return bytes.Join(parts, nil)
}
