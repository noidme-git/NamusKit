package main

import (
	"errors"
	"io"
	"io/fs"
	"net/http"
	"net/netip"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// yearLongCache is the Cache-Control of a blob at one of its own URLs: its bytes never change at its hash, and a
// purge drops a cache's copy of each of those URLs once the namespace stops serving it, where a purger is configured.
// The command configures none yet (purge.NoCache), so no shared cache may stand in front of it until one is.
const yearLongCache = "public, max-age=31536000, immutable"

// mostListed is the most descriptors one page of a list gives.
const mostListed = 1000

// serveBlob answers GET and HEAD of the blob hash names: once the namespace serves it, its bytes, with its stored
// type as their Content-Type and X-Content-Type-Options: nosniff, so no browser reads them as another type, and
// ranges and conditions as http.ServeContent gives them; and no blob for one it doesn't serve, pending, quarantined,
// banned or gone, alike.
func (s *site) serveBlob(w http.ResponseWriter, r *http.Request, hash string) {
	record := s.index.Record(hash)
	if !s.life.Serves(record) {
		s.refuse(w, noSuchBlob())
		return
	}
	file, err := s.store.Open(hash)
	if errors.Is(err, fs.ErrNotExist) {
		s.refuse(w, noSuchBlob())
		return
	}
	if err != nil {
		s.refuse(w, failed())
		return
	}
	defer func() { _ = file.Close() }()
	header := w.Header()
	header.Set("Content-Type", record.Blob.Type)
	header.Set("X-Content-Type-Options", "nosniff")
	header.Set("ETag", `"`+hash+`"`)
	header.Set("Cache-Control", s.cacheControl(r, record))
	s.counts.Add("served", 1)
	http.ServeContent(w, r, "", record.Stored, file)
}

// cacheControl is what a cache may keep of r's answer with record's blob: a year, at one of the blob's own URLs,
// which a purge drops; nothing at any other, such as another extension, a query, or the host in capitals, which no
// purge would reach.
func (s *site) cacheControl(r *http.Request, record bloblife.Record) string {
	own := r.URL.RawQuery == "" && !r.URL.ForceQuery && r.URL.RawPath == "" &&
		slices.Contains(record.URLs(s.origins...), "https://"+r.Host+r.URL.Path)
	if own {
		return yearLongCache
	}
	return "no-store"
}

// remove answers an owner's DELETE of the blob hash names (BUD-12): the key its authorization proves stops owning
// it, and the blob goes, its copies purged, once no owner is left.
func (s *site) remove(w http.ResponseWriter, r *http.Request, hash string) {
	authorization := r.Header.Get("Authorization")
	asked := blobauth.Request{Verb: blobauth.VerbDelete, Hash: hash}
	event, err := s.auth.Check(authorization, asked)
	if err != nil {
		s.refuse(w, s.authRefusal(err))
		return
	}
	_, effects, err := s.index.Update(hash, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		if record.Blob.Hash == "" {
			return record, bloblife.Effects{}, noSuchBlob()
		}
		next, effects, err := s.life.Delete(record, event.PubKey)
		if err != nil {
			return record, bloblife.Effects{}, err
		}
		if _, err := s.auth.Accept(authorization, asked); err != nil {
			return record, bloblife.Effects{}, s.authRefusal(err)
		}
		return next, effects, nil
	})
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	if effects.Purge {
		s.purge(r.Context())
	}
	s.counts.Add("deleted", 1)
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusNoContent)
}

// list answers GET /list/<pubkey> with the descriptors of the key's blobs (BUD-12), newest first, a page at a time:
// up to limit, after the blob cursor names. It answers the key alone, by its authorization, so no one learns what
// another uploaded.
func (s *site) list(w http.ResponseWriter, r *http.Request, owner string) {
	if (contract.Ref{Type: contract.RefKey, Value: owner}).Validate() != nil {
		s.refuse(w, invalid("not a key: 64 lowercase hex digits"))
		return
	}
	query := r.URL.Query()
	limit := mostListed
	if text := query.Get("limit"); text != "" {
		n, err := strconv.Atoi(text)
		if err != nil || n < 1 {
			s.refuse(w, invalid("the limit isn't a number above zero"))
			return
		}
		limit = min(n, mostListed)
	}
	event, err := s.auth.Check(r.Header.Get("Authorization"), blobauth.Request{Verb: blobauth.VerbList})
	if err != nil {
		s.refuse(w, s.authRefusal(err))
		return
	}
	if event.PubKey != owner {
		s.refuse(w, refused(http.StatusForbidden, nostr.CodeRestricted, "a key lists its own blobs alone"))
		return
	}
	records := bloblife.List(s.index.Owned(owner), owner)
	if cursor := query.Get("cursor"); cursor != "" {
		at := slices.IndexFunc(records, func(record bloblife.Record) bool { return record.Blob.Hash == cursor })
		if at < 0 {
			records = nil
		} else {
			records = records[at+1:]
		}
	}
	page := make([]bloblife.Descriptor, 0, min(limit, len(records)))
	for _, record := range records[:min(limit, len(records))] {
		page = append(page, record.Descriptor(s.origins[0]))
	}
	s.counts.Add("listed", 1)
	writeJSON(w, http.StatusOK, page)
}

// report answers PUT /report (BUD-09) from client, the address its networks' paces count it by. Once they let it,
// before a byte of the body is read, it reads a signed report of blobs, up to bloblife.MaxReportBytes and a byte
// more, and hands it to the moderators as a ticket draft about each blob it names that the namespace holds. Nothing
// the report says is kept.
func (s *site) report(w http.ResponseWriter, r *http.Request, client netip.Addr) {
	if limited, taken := s.reports.take(client); !taken {
		s.refuse(w, limited)
		return
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, bloblife.MaxReportBytes+1))
	if err != nil {
		s.refuse(w, invalid("the request's body ended early"))
		return
	}
	drafts, err := s.life.Report(raw, func(hash string) (bloblife.Record, bool) {
		record := s.index.Record(hash)
		return record, record.Blob.Hash != ""
	})
	if err != nil {
		s.refuse(w, s.refusalOf(err))
		return
	}
	for _, draft := range drafts {
		if _, err := s.drafts.Put(draft); err != nil {
			s.refuse(w, s.refusalOf(err))
			return
		}
	}
	s.counts.Add("reported", len(drafts))
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusNoContent)
}
