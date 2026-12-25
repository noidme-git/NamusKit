package main

import (
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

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
// quota; then it reads the bytes against the rules, hashing them into a temporary upload, and checks the hash. With
// the blob held, the namespace's policy decides, the authorization is taken once, and a new blob's bytes are kept.
// It answers with the blob's descriptor: 201 for a new blob, 200 for one the namespace held, of which it keeps the
// one copy. A new blob in a namespace that checks its blobs is checked from then on.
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
	kind, err := s.rules.Accept(io.TeeReader(r.Body, hasher))
	if err != nil {
		s.refuse(w, s.bodyRefusal(err))
		return
	}
	if err := (blob.Claims{Auth: event.TagValues("x"), Header: claimed}).Check(hasher.Digest()); err != nil {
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

// bodyRefusal is how the namespace answers an upload whose body Accept refused: by its rule that refused it, or,
// when the body ended before its length, as a request cut short.
func (s *site) bodyRefusal(err error) refusal {
	var reason blob.Reason
	if errors.As(err, &reason) {
		return s.refusalOf(err)
	}
	return invalid("the upload ended before its Content-Length")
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
