package blob_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestPreflightAnswersFromWhatTheUploaderDeclares: before any byte arrives, rules refuse a declared size of no bytes
// or more than MaxBytes, and, where they take images, a declared type that isn't one of theirs, its parameters aside;
// sealed bytes are taken whatever type they declare, and a declaration of no type passes.
func TestPreflightAnswersFromWhatTheUploaderDeclares(t *testing.T) {
	tests := []struct {
		name     string
		rules    blob.Rules
		size     int64
		declared string
		want     error
	}{
		{"a JPEG within the bounds", images(), 1000, "image/jpeg", nil},
		{"a PNG within the bounds", images(), 1000, "image/png", nil},
		{"a JPEG of the largest size", images(), 1 << 20, "image/jpeg", nil},
		{"no type declared", images(), 1000, "", nil},
		{"a type with parameters", images(), 1000, "image/jpeg; quality=high", nil},
		{"a type in capitals", images(), 1000, "IMAGE/JPEG", nil},
		{"no bytes", images(), 0, "image/jpeg", blob.Empty},
		{"a byte more than the largest", images(), 1<<20 + 1, "image/jpeg", blob.TooLarge},
		{"a type the rules don't take", images(), 1000, "image/webp", blob.WrongType},
		{"a PNG where only JPEG is taken", jpegOnly(), 1000, "image/png", blob.WrongType},
		{"text that isn't a type", images(), 1000, "a photo", blob.WrongType},
		{"sealed bytes declared as anything", sealedOnly(), 1000, "image/jpeg", nil},
		{"sealed bytes declared as octet-stream", sealedOnly(), 1000, "application/octet-stream", nil},
		{"sealed bytes of no size", sealedOnly(), 0, "application/octet-stream", blob.Empty},
		{"sealed bytes past the largest", sealedOnly(), 4097, "", blob.TooLarge},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.rules.Preflight(tc.size, tc.declared); !errors.Is(err, tc.want) {
				t.Fatalf("Preflight(%d, %q) = %v, want %v", tc.size, tc.declared, err, tc.want)
			}
		})
	}
}

// TestPreflightRefusesRulesThatArentWhole: rules Validate refuses answer no preflight, as they answer no upload.
func TestPreflightRefusesRulesThatArentWhole(t *testing.T) {
	broken := with(images(), func(r *blob.Rules) { r.MaxBytes = 0 })
	var refusals strict.Errors
	if err := broken.Preflight(1000, "image/jpeg"); !errors.As(err, &refusals) {
		t.Fatalf("Preflight with rules that aren't whole = %v, want their refusals", err)
	}
}
