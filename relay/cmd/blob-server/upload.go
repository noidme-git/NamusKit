package main

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ruleChecksAtOnce is the most uploads the server checks against their namespace's rules at once, across its
// namespaces (blob.Rules.Accept). A check holds the blob in memory, and an image's picture as it decodes, up to some
// 24 bytes a pixel of its namespace's maxPixels for a progressive JPEG: about 100 MB at 4 megapixels. So this bounds
// the memory checks take, whoever uploads, as no quota's allowance can. An upload's bytes arrive first, outside it,
// so a client on a slow network holds no check.
const ruleChecksAtOnce = 4

// newRuleChecks makes the checks of uploads against their rules that a server's namespaces share: a token for each
// that may run at once.
func newRuleChecks() chan struct{} {
	return make(chan struct{}, ruleChecksAtOnce)
}

// claimedHash reads the hash r's X-SHA-256 header gives for the blob it uploads, or will. The server takes no upload
// without one: it checks the authorization for that hash before a byte of the body is read, and the bytes against it
// once they are.
func claimedHash(r *http.Request) (string, error) {
	digest, err := blob.ParseDigest(r.Header.Get("X-SHA-256"))
	if err != nil {
		return "", invalid("X-SHA-256 isn't a blob's hash: 64 lowercase hex digits")
	}
	return digest.String(), nil
}

// upload answers PUT /upload (BUD-02) from client, the address the quota counts it by. Before a byte of the body is
// read, it checks the declared length against the namespace's rules, the authorization for the claimed hash, and the
// quota. Then it receives the bytes into a temporary upload, hashing them as they arrive, and checks the hash; and
// only then, once one of the server's checks is free, checks the bytes against the rules, so a client that sends
// slowly holds nothing other uploads wait for but its own key's and network's allowances. With the blob held, the
// namespace's policy decides, the authorization is taken once, and a new blob's bytes are kept. It answers with the
// blob's descriptor: 201 for a new blob, 200 for one the namespace held, of which it keeps the one copy. A new blob
// in a namespace that checks its blobs is checked from then on.
func (s *site) upload(w http.ResponseWriter, r *http.Request, client netip.Addr) {
	claimed, err := claimedHash(r)
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	if r.ContentLength < 0 {
		s.refuse(w, refused(http.StatusLengthRequired, nostr.CodeInvalid, "the upload gives no Content-Length"))
		return
	}
	if err := s.rules.Preflight(r.ContentLength, ""); err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	authorization := r.Header.Get("Authorization")
	asked := blobauth.Request{Verb: blobauth.VerbUpload, Hash: claimed}
	event, err := s.auth.Check(authorization, asked)
	if err != nil {
		s.refuse(w, s.authRefusal(err))
		return
	}
	admission, err := s.quota.Admit(quota.Upload{Key: event.PubKey, From: client, Bytes: int(r.ContentLength)})
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	defer admission.Done()
	upload, err := s.store.Create()
	if err != nil {
		s.refuse(w, failed())
		return
	}
	defer upload.Discard()
	hasher := blob.NewHasher(upload)
	if refusal, received := receive(hasher, r.Body, r.ContentLength); !received {
		s.refuse(w, refusal)
		return
	}
	if err := (blob.Claims{Auth: event.TagValues("x"), Header: claimed}).Check(hasher.Digest()); err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	kind, err := s.checkRules(r.Context(), upload, hasher.Size())
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	stored := contract.BlobRef{Hash: claimed, Type: string(kind), Size: hasher.Size()}
	known := false
	record, _, err := s.index.Update(claimed, func(held bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		known = held.Blob.Hash != ""
		next, err := s.life.Upload(event.PubKey, stored, held)
		if err != nil {
			return held, bloblife.Effects{}, err
		}
		if _, err := s.auth.Accept(authorization, asked); err != nil {
			return held, bloblife.Effects{}, s.authRefusal(err)
		}
		if !known {
			if err := upload.Commit(claimed); err != nil {
				return held, bloblife.Effects{}, err
			}
		}
		return next, bloblife.Effects{}, nil
	})
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	status, counter := http.StatusCreated, "uploaded"
	if known {
		status, counter = http.StatusOK, "uploaded.again"
	}
	s.counts.Add(counter, 1)
	if s.life.Due(record) {
		s.safety.watch(claimed)
	}
	writeJSON(w, status, record.Descriptor(s.origins[0]))
}

// receive copies an upload's body, length bytes as its Content-Length declares, to to, and returns false with its
// refusal when it can't: 400 for a body that ends before its length, as when its client stops sending, and the
// server's failure when to fails, as when the store does. It reads no more of the body than length, as the quota
// counted.
func receive(to io.Writer, body io.Reader, length int64) (refusal, bool) {
	from := &bodyReader{from: body}
	copied, err := io.Copy(to, io.LimitReader(from, length))
	switch {
	case from.err != nil || (err == nil && copied < length):
		return invalid("the upload ended before its Content-Length"), false
	case err != nil:
		return failed(), false
	}
	return refusal{}, true
}

// bodyReader reads a request's body, and keeps the error it fails with, but for its end, so a copy's failure to read
// is told from its failure to write.
type bodyReader struct {
	from io.Reader
	err  error
}

// Read reads from the body, and keeps the error it fails with.
func (b *bodyReader) Read(p []byte) (int, error) {
	n, err := b.from.Read(p)
	if err != nil && !errors.Is(err, io.EOF) {
		b.err = err
	}
	return n, err
}

// checkRules checks the upload's size bytes against the namespace's rules once one of the server's checks is free, and
// gives the blob's type; or refuses, unchecked, an upload whose request ends first, as when its client leaves. A rule's
// refusal is a blob.Reason, and a failure to read the bytes back the store's.
func (s *site) checkRules(ctx context.Context, upload blobstore.Upload, size int64) (blob.Type, error) {
	select {
	case s.ruleChecks <- struct{}{}:
	case <-ctx.Done():
		return "", invalid("the request ended before its blob was checked")
	}
	defer func() { <-s.ruleChecks }()
	return s.rules.Accept(io.NewSectionReader(upload, 0, size))
}

// preflight answers HEAD /upload (BUD-06) from what the request declares, before any byte is sent: X-SHA-256, the
// blob's X-Content-Length and X-Content-Type, and the authorization of its upload. It answers 200 for an upload the
// namespace would take as far as it can tell, and otherwise what the upload would be refused with, without taking
// the authorization or any of the quota.
func (s *site) preflight(w http.ResponseWriter, r *http.Request) {
	claimed, err := claimedHash(r)
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	length := r.Header.Get("X-Content-Length")
	if length == "" {
		s.refuse(w, refused(http.StatusLengthRequired, nostr.CodeInvalid, "the preflight gives no X-Content-Length"))
		return
	}
	size, err := strconv.ParseUint(length, 10, 63)
	if err != nil {
		s.refuse(w, invalid("X-Content-Length isn't a number of bytes"))
		return
	}
	if err := s.rules.Preflight(int64(size), r.Header.Get("X-Content-Type")); err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	event, err := s.auth.Check(r.Header.Get("Authorization"), blobauth.Request{Verb: blobauth.VerbUpload,
		Hash: claimed})
	if err != nil {
		s.refuse(w, s.authRefusal(err))
		return
	}
	// The policy's decision on an upload reads the bans and the blob's owners, not its type, which it only needs
	// given: the namespace's first stands in for the one the bytes will show.
	declared := contract.BlobRef{Hash: claimed, Type: string(s.rules.Types[0]), Size: int64(size)}
	if _, err := s.life.Upload(event.PubKey, declared, s.index.Record(claimed)); err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	s.counts.Add("preflights", 1)
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
}
