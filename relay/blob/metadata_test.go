package blob_test

import (
	"bytes"
	"compress/zlib"
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The metadata the tests put into images: each as an encoder or a camera writes it, with a place in it where one
// can go.

// exifWithLocation is an APP1 Exif payload: a big-endian TIFF header, an IFD0 whose one entry points to a GPS IFD,
// and that GPS IFD with a latitude's reference.
func exifWithLocation() []byte {
	return joined([]byte("Exif\x00\x00"), tiffWithLocation())
}

// tiffWithLocation is the TIFF structure Exif carries, as PNG's eXIf chunk holds it too.
func tiffWithLocation() []byte {
	return []byte("MM\x00\x2a\x00\x00\x00\x08" + // the header, and IFD0 at 8
		"\x00\x01" + "\x88\x25\x00\x04\x00\x00\x00\x01\x00\x00\x00\x1a" + "\x00\x00\x00\x00" + // GPSInfo, the GPS IFD at 26
		"\x00\x01" + "\x00\x01\x00\x02\x00\x00\x00\x02N\x00\x00\x00" + "\x00\x00\x00\x00") // GPSLatitudeRef "N"
}

// xmpWithLocation is an APP1 XMP payload: Adobe's namespace, then a packet with a latitude in it.
func xmpWithLocation() []byte {
	return []byte("http://ns.adobe.com/xap/1.0/\x00" + xmpPacket())
}

// xmpPacket is an XMP packet with a latitude in it.
func xmpPacket() string {
	return `<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">` +
		`<rdf:Description xmlns:exif="http://ns.adobe.com/exif/1.0/" exif:GPSLatitude="12,58.0N"/></rdf:RDF></x:xmpmeta>`
}

// iptc is an APP13 payload: Photoshop's resource block with an IPTC record.
func iptc() []byte {
	return []byte("Photoshop 3.0\x00" + "8BIM\x04\x04\x00\x00\x00\x00\x00\x08" + "\x1c\x02\x5a\x00\x04Home")
}

// jfif is an APP0 JFIF payload: version 1.2, square pixels and no thumbnail.
func jfif() []byte {
	return []byte("JFIF\x00\x01\x02\x00\x00\x01\x00\x01\x00\x00")
}

// jfifWithThumbnail is an APP0 JFIF payload with a 1 by 1 thumbnail after its fields: three bytes of RGB.
func jfifWithThumbnail() []byte {
	return []byte("JFIF\x00\x01\x02\x00\x00\x01\x00\x01\x01\x01\xff\x00\x00")
}

// jfifClaimingAThumbnail is an APP0 JFIF payload whose fields say there's a thumbnail its 14 bytes don't hold.
func jfifClaimingAThumbnail() []byte {
	return []byte("JFIF\x00\x01\x02\x00\x00\x01\x00\x01\x00\x01")
}

// jfxx is an APP0 JFIF extension payload holding a thumbnail coded as a JPEG: a whole second image, which can carry
// metadata of its own.
func jfxx(thumbnail []byte) []byte {
	return joined([]byte("JFXX\x00\x10"), thumbnail)
}

// page is a web page with a script in it, as a polyglot hides one in an image.
func page() []byte {
	return []byte("<html><script>alert(1)</script></html>")
}

// archive is the start of a ZIP archive, as a polyglot hides one in an image.
func archive() []byte {
	return []byte("PK\x03\x04\x14\x00\x00\x00\x08\x00")
}

// iccProfile is an APP2 payload that holds the first and only part of an ICC profile.
func iccProfile() []byte {
	return joined([]byte("ICC_PROFILE\x00\x01\x01"), make([]byte, 128))
}

// adobe is an APP14 Adobe payload, saying the colours are YCbCr.
func adobe() []byte {
	return []byte("Adobe\x00\x64\x00\x00\x00\x00\x01")
}

// compressed is data compressed with zlib, as PNG's zTXt and iCCP chunks hold it.
func compressed(t *testing.T, data string) []byte {
	t.Helper()
	var out bytes.Buffer
	writer := zlib.NewWriter(&out)
	if _, err := writer.Write([]byte(data)); err != nil {
		t.Fatal(err)
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// The JPEG markers the tests put segments in.
const (
	app0  = 0xE0
	app1  = 0xE1
	app2  = 0xE2
	app3  = 0xE3
	app13 = 0xED
	app14 = 0xEE
	com   = 0xFE
)

func TestAcceptRefusesMetadata(t *testing.T) {
	photo := jpegOf(t, 64, 48)
	drawing := pngOf(t, 64, 48)
	tests := []struct {
		name  string
		rules blob.Rules
		data  []byte
	}{
		{"a location in Exif", jpegOnly(), withSegments(photo, segment(app1, exifWithLocation()))},
		{"a location in XMP", jpegOnly(), withSegments(photo, segment(app1, xmpWithLocation()))},
		{"a comment", jpegOnly(), withSegments(photo, segment(com, []byte("taken at home")))},
		{"a comment after the scan", jpegOnly(), beforeEnd(photo, segment(com, []byte("taken at home")))},
		{"IPTC", jpegOnly(), withSegments(photo, segment(app13, iptc()))},
		{"Exif after the kept segments", jpegOnly(),
			withSegments(photo, segment(app0, jfif()), segment(app2, iccProfile()), segment(app1, exifWithLocation()))},
		{"an APPn segment the kept ones don't name", jpegOnly(), withSegments(photo, segment(app3, []byte("anything")))},
		{"an APP2 segment that isn't an ICC profile", jpegOnly(),
			withSegments(photo, segment(app2, []byte("MPF\x00MM\x00\x2a\x00\x00\x00\x08")))},
		{"a page in APP0, a polyglot", jpegOnly(), withSegments(photo, segment(app0, page()))},
		{"a page after JFIF's fields", jpegOnly(), withSegments(photo, segment(app0, joined(jfif(), page())))},
		{"JFIF with a thumbnail", jpegOnly(), withSegments(photo, segment(app0, jfifWithThumbnail()))},
		{"JFIF claiming a thumbnail", jpegOnly(), withSegments(photo, segment(app0, jfifClaimingAThumbnail()))},
		{"a JFXX thumbnail, a second JPEG", jpegOnly(),
			withSegments(photo, segment(app0, jfif()), segment(app0, jfxx(jpegOf(t, 8, 8))))},
		{"an archive in APP14, a polyglot", jpegOnly(), withSegments(photo, segment(app14, archive()))},
		{"an archive after Adobe's fields", jpegOnly(), withSegments(photo, segment(app14, joined(adobe(), archive())))},
		{"a location in a PNG's eXIf", images(), withChunks(drawing, chunk("eXIf", tiffWithLocation()))},
		{"a PNG's tEXt", images(), withChunks(drawing, chunk("tEXt", []byte("Comment\x00taken at home")))},
		{"a PNG's zTXt", images(),
			withChunks(drawing, chunk("zTXt", joined([]byte("Comment\x00\x00"), compressed(t, "taken at home"))))},
		{"XMP in a PNG's iTXt", images(),
			withChunks(drawing, chunk("iTXt", []byte("XML:com.adobe.xmp\x00\x00\x00\x00\x00"+xmpPacket())))},
		{"a PNG's tIME", images(), withChunks(drawing, chunk("tIME", []byte("\x07\xea\x0c\x17\x08\x00\x00")))},
		{"a PNG's chunk the kept ones don't name", images(), withChunks(drawing, chunk("prVt", []byte("anything")))},
		{"a PNG's animation", images(), withChunks(drawing, chunk("acTL", make([]byte, 8)))},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			checkAccept(t, tc.rules, tc.data, "", blob.WithMetadata)
		})
	}
}

func TestAcceptKeepsWhatDrawsThePicture(t *testing.T) {
	photo := jpegOf(t, 64, 48)
	drawing := pngOf(t, 64, 48)
	tests := []struct {
		name     string
		rules    blob.Rules
		data     []byte
		wantType blob.Type
	}{
		{"a clean JPEG", jpegOnly(), photo, blob.JPEG},
		{"JFIF", jpegOnly(), withSegments(photo, segment(app0, jfif())), blob.JPEG},
		{"an ICC profile", jpegOnly(), withSegments(photo, segment(app2, iccProfile())), blob.JPEG},
		{"Adobe's colour transform", jpegOnly(), withSegments(photo, segment(app14, adobe())), blob.JPEG},
		{"all three", jpegOnly(),
			withSegments(photo, segment(app0, jfif()), segment(app2, iccProfile()), segment(app14, adobe())), blob.JPEG},
		{"a clean PNG", images(), drawing, blob.PNG},
		{"a PNG's sRGB and density", images(), withChunks(drawing,
			chunk("sRGB", []byte{0}), chunk("pHYs", []byte("\x00\x00\x0b\x13\x00\x00\x0b\x13\x01"))), blob.PNG},
		{"a PNG's ICC profile and gamma", images(), withChunks(drawing,
			chunk("iCCP", joined([]byte("profile\x00\x00"), compressed(t, "a profile"))),
			chunk("gAMA", []byte("\x00\x00\xb1\x8f"))), blob.PNG},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			checkAccept(t, tc.rules, tc.data, tc.wantType, "")
		})
	}
}

func TestMetadataRule(t *testing.T) {
	located := withSegments(jpegOf(t, 64, 48), segment(app1, exifWithLocation()))
	tests := []struct {
		name     string
		rules    blob.Rules
		wantType blob.Type
		want     blob.Reason
		refusals strict.Errors
	}{
		{"images refuse metadata when the rules don't say", jpegOnly(), "", blob.WithMetadata, nil},
		{"images refuse metadata when the rules say refuse",
			with(jpegOnly(), func(r *blob.Rules) { r.Metadata = blob.RefuseMetadata }), "", blob.WithMetadata, nil},
		{"sealed bytes are taken unread, metadata and all", sealedOnly(), blob.Sealed, "", nil},
		{"images can't ignore metadata", with(images(), func(r *blob.Rules) { r.Metadata = blob.IgnoreMetadata }), "", "",
			strict.Errors{{Path: "$.metadata", Problem: blob.MetadataIgnoredForImages}}},
		{"sealed bytes must say they're never read", with(sealedOnly(), func(r *blob.Rules) { r.Metadata = "" }), "", "",
			strict.Errors{{Path: "$.metadata", Problem: blob.MetadataReadForSealed}}},
		{"sealed bytes can't refuse metadata they never read",
			with(sealedOnly(), func(r *blob.Rules) { r.Metadata = blob.RefuseMetadata }), "", "",
			strict.Errors{{Path: "$.metadata", Problem: blob.MetadataReadForSealed}}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if tc.refusals != nil {
				var got strict.Errors
				if err := tc.rules.Validate(); !errors.As(err, &got) || !equalErrors(got, tc.refusals) {
					t.Fatalf("Validate = %v; want %v", err, tc.refusals)
				}
				return
			}
			checkAccept(t, tc.rules, located, tc.wantType, tc.want)
		})
	}
}

func TestMetadataRuleFromAProfile(t *testing.T) {
	tests := []struct {
		json string
		want blob.MetadataRule
		err  strict.Errors
	}{
		{`{"metadata":"refuse"}`, blob.RefuseMetadata, nil},
		{`{"metadata":"ignore"}`, blob.IgnoreMetadata, nil},
		{`{"metadata":"strip"}`, "", strict.Errors{{Path: "$.metadata", Problem: blob.BadMetadataRule}}},
		{`{"metadata":"Refuse"}`, "", strict.Errors{{Path: "$.metadata", Problem: blob.BadMetadataRule}}},
	}
	for _, tc := range tests {
		t.Run(tc.json, func(t *testing.T) {
			var rules blob.Rules
			err := strict.Decode([]byte(tc.json), &rules)
			if tc.err == nil {
				if err != nil || rules.Metadata != tc.want {
					t.Fatalf("Decode = %v, metadata %q; want %q", err, rules.Metadata, tc.want)
				}
				return
			}
			var got strict.Errors
			if !errors.As(err, &got) || !equalErrors(got, tc.err) {
				t.Fatalf("Decode = %v; want %v", err, tc.err)
			}
		})
	}
}
