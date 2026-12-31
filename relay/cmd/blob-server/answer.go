package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// refusal is how the server answers a request it doesn't carry out: a status, the reason X-Reason gives it (BUD-06),
// as package nostr writes a reason, with the rule's id where a rule of the namespace refused it, and how long to wait
// for a quota. Its words are fixed text: never anything the request held. It is an error too, so a decision the index
// runs can return one.
type refusal struct {
	status int
	reason nostr.Reason
	retry  time.Duration
}

// Error renders the refusal as X-Reason gives it.
func (r refusal) Error() string {
	return r.reason.String()
}

// refused is a refusal with status, code and words, and no rule.
func refused(status int, code nostr.Code, words string) refusal {
	return refusal{status: status, reason: nostr.Reason{Code: code, Words: words}}
}

// noSuchBlob refuses a request for a blob the namespace doesn't serve, or a path that names none: alike, so an answer
// never tells a blob held back from one never held.
func noSuchBlob() refusal {
	return refused(http.StatusNotFound, nostr.CodeRestricted, "no such blob")
}

// invalid refuses a request that breaks the protocol, in words that say how.
func invalid(words string) refusal {
	return refused(http.StatusBadRequest, nostr.CodeInvalid, words)
}

// failed answers a request the server failed, as when its store or its index failed.
func failed() refusal {
	return refused(http.StatusInternalServerError, nostr.CodeError, "the server failed")
}

// refusalOf is how the namespace answers err, in its words (refusalIn).
func (s *site) refusalOf(err error) refusal {
	return refusalIn(s.words, err)
}

// refusalIn is how the server answers err: a refusal as it is; one by a namespace's rules or its policy, by its id,
// after its words in words; the quota's; and anything else as the server's own failure, whose text, which may name a
// file or a blob, stays out of the answer.
func refusalIn(words refusalWords, err error) refusal {
	var (
		own     refusal
		rule    blob.Reason
		life    bloblife.Reason
		measure quota.Refusal
	)
	switch {
	case errors.As(err, &own):
		return own
	case errors.As(err, &rule):
		status, code := blobStatus(rule)
		return refusal{status: status, reason: nostr.Reason{Code: code, Words: words.of(ruleID(rule)),
			Rule: string(rule)}}
	case errors.As(err, &life):
		status, code := lifeStatus(life)
		return refusal{status: status, reason: nostr.Reason{Code: code, Words: words.of(ruleID(life)),
			Rule: string(life)}}
	case errors.As(err, &measure):
		if measure.Measure == quota.MeasureStored || measure.Measure == quota.MeasureStoredBlobs {
			return refused(http.StatusInsufficientStorage, nostr.CodeError, measure.Error())
		}
		limited := refused(http.StatusTooManyRequests, nostr.CodeRateLimited, measure.Error())
		if measure.RetryAfter != ratelimit.Never {
			limited.retry = measure.RetryAfter
		}
		return limited
	case errors.Is(err, quota.ErrUpload):
		return invalid(quota.ErrUpload.Error())
	}
	return failed()
}

// blobStatus is the status and code of a refusal by a namespace's rules for its blobs.
func blobStatus(reason blob.Reason) (int, nostr.Code) {
	switch reason {
	case blob.TooLarge, blob.SideTooLong, blob.TooManyPixels:
		return http.StatusRequestEntityTooLarge, nostr.CodeInvalid
	case blob.WrongType:
		return http.StatusUnsupportedMediaType, nostr.CodeInvalid
	case blob.AuthMismatch, blob.HeaderMismatch:
		return http.StatusConflict, nostr.CodeInvalid
	case blob.UnknownHost:
		return http.StatusMisdirectedRequest, nostr.CodeRestricted
	}
	return http.StatusBadRequest, nostr.CodeInvalid
}

// lifeStatus is the status and code of a refusal by a namespace's policy for its blobs' lives.
func lifeStatus(reason bloblife.Reason) (int, nostr.Code) {
	switch reason {
	case bloblife.Banned, bloblife.BannedKey:
		return http.StatusForbidden, nostr.CodeBlocked
	case bloblife.OwnersFull, bloblife.NotOwner:
		return http.StatusForbidden, nostr.CodeRestricted
	case bloblife.NoReports, bloblife.NotHeld:
		return http.StatusNotFound, nostr.CodeRestricted
	}
	return http.StatusBadRequest, nostr.CodeInvalid
}

// vouchWait is how long a request is told to wait while a namespace first reads the keys its relay knows: about as
// long as that read takes on the relay's own port.
const vouchWait = 5 * time.Second

// authRefusal is how the namespace answers an authorization blobauth refuses: 403 for a key that may not upload, and
// 401 for any other, with the refusal's own words, which say what's wrong with the authorization, never what it held.
// While the namespace first reads the keys its relay knows, it can't vouch for a key it hasn't seen yet: so a key
// that may not upload is told to come back then, with 503 and Retry-After, which a client tries again, rather than
// refused for good.
func (s *site) authRefusal(err error) refusal {
	words := "the authorization is refused"
	var problem strict.Problem
	if errors.As(err, &problem) {
		words = string(problem)
	}
	if !errors.Is(err, blobauth.NotAnUploader) {
		return refused(http.StatusUnauthorized, nostr.CodeCredentialRequired, words)
	}
	if s.authors != nil {
		select {
		case <-s.authors.ready():
		default:
			wait := refused(http.StatusServiceUnavailable, nostr.CodeError,
				"the server is still reading the keys its relay knows")
			wait.retry = vouchWait
			return wait
		}
	}
	return refused(http.StatusForbidden, nostr.CodeRestricted, words)
}

// refuse answers with the refusal: its status, X-Reason and Retry-After, and no body, under Cache-Control: no-store,
// so no cache keeps a refusal once the request would pass.
func refuse(w http.ResponseWriter, r refusal) {
	header := w.Header()
	header.Set("X-Reason", r.reason.String())
	header.Set("Cache-Control", "no-store")
	if r.retry > 0 {
		header.Set("Retry-After", strconv.FormatInt(int64((r.retry+time.Second-1)/time.Second), 10))
	}
	w.WriteHeader(r.status)
}

// writeJSON answers with status and value as JSON, under Cache-Control: no-store.
func writeJSON(w http.ResponseWriter, status int, value any) {
	body, err := json.Marshal(value)
	if err != nil {
		refuse(w, failed())
		return
	}
	header := w.Header()
	header.Set("Content-Type", "application/json")
	header.Set("Cache-Control", "no-store")
	header.Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(status)
	_, _ = w.Write(body)
}
