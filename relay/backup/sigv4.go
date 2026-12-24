package backup

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"time"
)

// The parts of Signature Version 4 that are the same for every request the S3 target signs.
const (
	sigv4Algorithm = "AWS4-HMAC-SHA256"
	sigv4Service   = "s3"
	sigv4Request   = "aws4_request"
	amzDateFormat  = "20060102T150405Z"
	scopeDate      = "20060102"
)

// signedRequest is what Signature Version 4 signs of a request: its method; its path, escaped as escapePath
// escapes it; its headers, each a lower-case name and its value, in order by name; and the hex SHA-256 of its
// payload. It has no query.
type signedRequest struct {
	method  string
	path    string
	headers [][2]string
	payload string
}

// s3Access is what signs requests to a store: its region, and an access key's ID and secret. The secret is held by a
// function, so no reflection, such as fmt's, reaches it.
type s3Access struct {
	region string
	keyID  string
	secret func() []byte
}

// authorization is the Authorization header that signs r for access at at, by Signature Version 4 for S3: the
// canonical request, its hash in the string to sign, and the signature with the key derived for the day, the region
// and the service.
func authorization(r signedRequest, access s3Access, at time.Time) string {
	at = at.UTC()
	names := make([]string, len(r.headers))
	var canonical strings.Builder
	canonical.WriteString(r.method + "\n" + r.path + "\n\n")
	for index, header := range r.headers {
		names[index] = header[0]
		canonical.WriteString(header[0] + ":" + strings.TrimSpace(header[1]) + "\n")
	}
	signed := strings.Join(names, ";")
	canonical.WriteString("\n" + signed + "\n" + r.payload)

	scope := at.Format(scopeDate) + "/" + access.region + "/" + sigv4Service + "/" + sigv4Request
	hashed := sha256.Sum256([]byte(canonical.String()))
	toSign := sigv4Algorithm + "\n" + at.Format(amzDateFormat) + "\n" + scope + "\n" + hex.EncodeToString(hashed[:])

	secret := access.secret()
	key := hmacOf(append([]byte("AWS4"), secret...), at.Format(scopeDate))
	clear(secret)
	for _, part := range []string{access.region, sigv4Service, sigv4Request} {
		key = hmacOf(key, part)
	}
	return sigv4Algorithm + " Credential=" + access.keyID + "/" + scope + ",SignedHeaders=" + signed +
		",Signature=" + hex.EncodeToString(hmacOf(key, toSign))
}

// hmacOf is HMAC-SHA256 of data under key.
func hmacOf(key []byte, data string) []byte {
	mac := hmac.New(sha256.New, key)
	mac.Write([]byte(data))
	return mac.Sum(nil)
}

// escapePath escapes a path as Signature Version 4 for S3 does: each byte but the unreserved ones, ASCII letters,
// digits, "-", ".", "_" and "~", and the slashes between its parts, as "%" and two upper-case hex digits.
func escapePath(path string) string {
	var escaped strings.Builder
	for _, c := range []byte(path) {
		if c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || strings.IndexByte("-._~/", c) >= 0 {
			escaped.WriteByte(c)
		} else {
			escaped.WriteString("%" + strings.ToUpper(hex.EncodeToString([]byte{c})))
		}
	}
	return escaped.String()
}
