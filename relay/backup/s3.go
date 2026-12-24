package backup

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

const (
	// ErrCredentials is a credentials file that doesn't hold, as one JSON object and nothing else, the storage's
	// "region" and an access key's "access_key_id", each of ASCII letters, digits, "-" and "_", and its
	// "secret_access_key". It never quotes the file.
	ErrCredentials Error = "backup: a credentials file that doesn't hold the storage's region, access key ID and secret"
	// ErrStorage is storage that didn't take a backup: it answered with a status other than success. Its error gives
	// the status, never what the storage wrote with it.
	ErrStorage Error = "backup: the storage didn't take the backup"
)

// S3 keeps backups in storage that speaks S3's protocol, as many providers' object storage does: each backup is an
// object put at the target's link, followed by its name, signed with Signature Version 4. It never prints its
// secret: fmt gives its link alone, with every verb.
type S3 struct {
	link   url.URL
	access s3Access
	client *http.Client
	now    func() time.Time
}

// credentialsFile is what a credentials file holds.
type credentialsFile struct {
	Region          *string `json:"region"`
	AccessKeyID     *string `json:"access_key_id"`
	SecretAccessKey *string `json:"secret_access_key"`
}

// NewS3 makes the target that puts backups at link: an https link to a bucket, as path-style or virtual-hosted, and
// any folder in it, with no credentials, query or fragment. The credentials file, read through keyfile, holds the
// storage's region and an access key, as ErrCredentials says. Requests go through client, which never follows a
// redirect for them, and are signed at now's time. It returns ErrOptions for a link it refuses, and ErrCredentials.
func NewS3(link string, credentials keyfile.Key, client *http.Client, now func() time.Time) (*S3, error) {
	parsed, err := url.Parse(link)
	if err != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" ||
		parsed.ForceQuery || parsed.Fragment != "" || parsed.Opaque != "" {
		return nil, fmt.Errorf("%w: storage's link isn't https with a host, and nothing but a path after it",
			ErrOptions)
	}
	if client == nil || now == nil {
		return nil, fmt.Errorf("%w: storage needs a client and a clock", ErrOptions)
	}
	access, err := readCredentials(credentials)
	if err != nil {
		return nil, err
	}
	parsed.Path = strings.TrimSuffix(parsed.Path, "/")
	parsed.RawPath = ""
	once := *client
	once.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return &S3{link: *parsed, access: access, client: &once, now: now}, nil
}

// readCredentials reads a credentials file, strictly.
func readCredentials(credentials keyfile.Key) (s3Access, error) {
	held := credentials.Bytes()
	defer clear(held)
	var read credentialsFile
	if err := strict.Decode(held, &read); err != nil || read.Region == nil || read.AccessKeyID == nil ||
		read.SecretAccessKey == nil || !isScopePart(*read.Region) || !isScopePart(*read.AccessKeyID) ||
		!isSecret(*read.SecretAccessKey) {
		return s3Access{}, ErrCredentials
	}
	secret := []byte(*read.SecretAccessKey)
	return s3Access{region: *read.Region, keyID: *read.AccessKeyID, secret: func() []byte {
		return append([]byte(nil), secret...)
	}}, nil
}

// isScopePart reports whether text may stand in a signature's scope: ASCII letters, digits, "-" and "_".
func isScopePart(text string) bool {
	return text != "" && strings.Trim(text,
		"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_") == ""
}

// isSecret reports whether text may be a secret access key: printable ASCII with no space.
func isSecret(text string) bool {
	for _, c := range []byte(text) {
		if c <= ' ' || c > '~' {
			return false
		}
	}
	return text != ""
}

// Format writes the target's link alone, whatever the verb, so its secret never prints through fmt.
func (s S3) Format(f fmt.State, _ rune) {
	io.WriteString(f, "backup.S3("+s.link.Redacted()+")")
}

// Put puts the backup at the target's link followed by its name: it reads the backup once for its SHA-256, which
// the signature covers, then sends it. It returns ErrStorage for a status other than success.
func (s *S3) Put(ctx context.Context, name string, backup io.ReadSeeker) error {
	if err := checkName(name); err != nil {
		return err
	}
	if _, err := backup.Seek(0, io.SeekStart); err != nil {
		return err
	}
	hash := sha256.New()
	size, err := io.Copy(hash, backup)
	if err != nil {
		return err
	}
	if _, err := backup.Seek(0, io.SeekStart); err != nil {
		return err
	}
	payload, at := hex.EncodeToString(hash.Sum(nil)), s.now().UTC()
	target := s.link
	target.Path += "/" + name
	target.RawPath = escapePath(target.Path)
	request, err := http.NewRequestWithContext(ctx, http.MethodPut, target.String(),
		io.NopCloser(io.LimitReader(backup, size)))
	if err != nil {
		return err
	}
	request.ContentLength = size
	request.Header.Set("X-Amz-Content-Sha256", payload)
	request.Header.Set("X-Amz-Date", at.Format(amzDateFormat))
	request.Header.Set("Authorization", authorization(signedRequest{
		method: http.MethodPut,
		path:   target.RawPath,
		headers: [][2]string{
			{"host", target.Host},
			{"x-amz-content-sha256", payload},
			{"x-amz-date", at.Format(amzDateFormat)},
		},
		payload: payload,
	}, s.access, at))
	response, err := s.client.Do(request)
	if err != nil {
		return fmt.Errorf("backup: putting the backup in storage: %w", err)
	}
	defer response.Body.Close()
	io.Copy(io.Discard, io.LimitReader(response.Body, 64<<10))
	if response.StatusCode < 200 || response.StatusCode > 299 {
		return fmt.Errorf("%w: %s", ErrStorage, response.Status)
	}
	return nil
}
