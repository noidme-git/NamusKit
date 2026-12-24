package blob_test

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"errors"
	"io"
	"runtime"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
)

// A decompression bomb is a small upload that would decode to far more memory than it takes: a PNG whose IDAT
// inflates to gigabytes, or an image whose header claims more pixels than its data holds. Accept is held to counts
// here, never to a time: the bytes it reads of an upload, and the bytes of memory it allocates while it refuses one.

// pngBomb is a real PNG of side by side grey pixels, all of them black, compressed as an encoder compresses them: a
// file of a few kilobytes per thousand pixels a side, whose IDAT inflates to side times side bytes of pixels.
func pngBomb(t *testing.T, side int) []byte {
	t.Helper()
	var idat bytes.Buffer
	writer, err := zlib.NewWriterLevel(&idat, zlib.BestCompression)
	if err != nil {
		t.Fatal(err)
	}
	row := make([]byte, 1+side) // the filter byte, 0 for none, then the row's pixels
	for range side {
		if _, err := writer.Write(row); err != nil {
			t.Fatal(err)
		}
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	header := binary.BigEndian.AppendUint32(nil, uint32(side))
	header = binary.BigEndian.AppendUint32(header, uint32(side))
	header = append(header, 8, 0, 0, 0, 0) // 8 bits of grey, deflate, adaptive filters, no interlace
	return joined([]byte("\x89PNG\r\n\x1a\n"), chunk("IHDR", header), chunk("IDAT", idat.Bytes()), chunk("IEND", nil))
}

// allocated is how many bytes of memory run allocates, as the runtime counts them.
func allocated(run func()) uint64 {
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	run()
	runtime.ReadMemStats(&after)
	return after.TotalAlloc - before.TotalAlloc
}

// bombRules take JPEG and PNG up to 256 KiB and a mebipixel, with sides as long as the formats allow, so a bomb
// meets the pixel bound rather than the side bound.
func bombRules() blob.Rules {
	return blob.Rules{Types: []blob.Type{blob.JPEG, blob.PNG}, MaxBytes: 256 << 10, MaxPixels: 1 << 20, MaxSide: 1 << 32}
}

// readBudget is the most memory Accept may allocate while it refuses an upload under rules: what reading MaxBytes
// and one byte more takes, readFactor times over, and 64 KiB for the decoders' headers and tables. A picture's pixels
// never fit in it: the bombs below hold 64 MiB and more.
func readBudget(rules blob.Rules) uint64 {
	return readFactor*uint64(rules.MaxBytes+1) + 64<<10
}

func TestPNGBombIsARealImage(t *testing.T) {
	// The bomb's builder makes a PNG that decodes whole: the same builder, at a side the rules take.
	checkAccept(t, bombRules(), pngBomb(t, 64), blob.PNG, "")
}

func TestAcceptRefusesABombBeforeDecodingIt(t *testing.T) {
	rules := bombRules()
	tests := []struct {
		name string
		data []byte
	}{
		{"a PNG whose IDAT inflates to 64 MiB of pixels", pngBomb(t, 8192)},
		{"a JPEG whose frame claims 60000 by 60000 pixels", jpegClaiming(t, 60000, 60000)},
		{"a PNG whose header claims 2^20 by 2^20 pixels", pngClaiming(t, 1<<20, 1<<20)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if size := len(tc.data); size > int(rules.MaxBytes) {
				t.Fatalf("the bomb is %d bytes, more than the rules take: it would be refused for its size", size)
			}
			var err error
			used := allocated(func() { _, err = rules.Accept(bytes.NewReader(tc.data)) })
			var reason blob.Reason
			if !errors.As(err, &reason) || reason != blob.TooManyPixels {
				t.Fatalf("Accept = %v; want the reason %s", err, blob.TooManyPixels)
			}
			if budget := readBudget(rules); used > budget {
				t.Fatalf("Accept allocated %d bytes to refuse a bomb; at most %d, so no pixel was decoded", used, budget)
			}
		})
	}
}

// zeros is an upload of n zero bytes, which counts how many of them were read.
type zeros struct {
	left, read int64
}

// Read reads the next of the upload's zeros.
func (z *zeros) Read(p []byte) (int, error) {
	if z.left == 0 {
		return 0, io.EOF
	}
	n := int(min(int64(len(p)), z.left))
	clear(p[:n])
	z.left -= int64(n)
	z.read += int64(n)
	return n, nil
}

func TestAcceptReadsAtMostMaxBytesAndOne(t *testing.T) {
	tests := []struct {
		name  string
		rules blob.Rules
	}{
		{"images", bombRules()},
		{"sealed bytes", sealedOnly()},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			upload := &zeros{left: 64 << 20}
			var err error
			used := allocated(func() { _, err = tc.rules.Accept(upload) })
			var reason blob.Reason
			if !errors.As(err, &reason) || reason != blob.TooLarge {
				t.Fatalf("Accept = %v; want the reason %s", err, blob.TooLarge)
			}
			if want := int64(tc.rules.MaxBytes) + 1; upload.read != want {
				t.Fatalf("Accept read %d bytes of a 64 MiB upload; want %d, maxBytes and one", upload.read, want)
			}
			if budget := readBudget(tc.rules); used > budget {
				t.Fatalf("Accept allocated %d bytes to refuse a 64 MiB upload; at most %d", used, budget)
			}
		})
	}
}
