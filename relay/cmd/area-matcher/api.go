package main

import (
	"container/heap"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// watchPath is the path the API keeps watches under: each at its ID, one path segment, percent-encoded.
const watchPath = "/watch/v1/"

// The outcomes the API counts, one for each request: what it did, or why it refused.
const (
	countPut         = "watches.put"
	countDeleted     = "watches.deleted"
	countUnknown     = "watches.unknown"
	countRequest     = "refused.request"
	countSize        = "refused.size"
	countCredential  = "refused.credential"
	countBody        = "refused.body"
	countOwner       = "refused.owner"
	countFull        = "refused.full"
	countStoreFailed = "store.failed"
)

// apiCountNames are the names of the outcomes the API counts.
func apiCountNames() []string {
	return []string{countPut, countDeleted, countUnknown, countRequest, countSize, countCredential, countBody,
		countOwner, countFull, countStoreFailed}
}

// watchAPI answers devices' requests for their watches: PUT /watch/v1/<id> puts the watch the body gives, and DELETE
// there deletes it, each with a NIP-98 credential (package httpauth) by the watch's owner, whose key the watch is
// kept under beside its ID. It answers 204 once it's done; 400 for a body or an ID it can't take, its words naming
// the field, never its value; 401, with WWW-Authenticate: Nostr, for a credential missing, wrong or taken before;
// 403 for an owner that keeps as many watches as it may; 404 for a watch it doesn't have, another key's among them,
// and for any other path; 405 for any other method; 413 for a body larger than it takes; 503 while it keeps as many
// watches as it may; and 500 when its store fails. Several goroutines may use it at once.
type watchAPI struct {
	// store keeps the watches.
	store *watchstore.Store
	// profile is the profile as it is now, which each request takes its limits and its credential's window from.
	profile func() profile
	// origin is the API's origin as devices reach it, which a request's credential names before its path.
	origin string
	// bodyBytes is the most bytes a request's body holds.
	bodyBytes int64
	// spent remembers the credentials taken, so none is taken twice.
	spent *spentCredentials
	// events is told of each watch the store keeps or lets go at a device's request.
	events watchEvents
	// now is the matcher's clock.
	now func() time.Time
	// count counts one of the outcomes apiCountNames gives.
	count func(name string)
	// log takes a line when the store fails, which names no watch or key.
	log func(line string)
}

// watchEvents is told of each watch the API's store keeps or lets go at a device's request, once it has: the alerter,
// which paces each watch as its device last put it.
type watchEvents interface {
	// put tells of w, which its device put under key at now.
	put(key watch.Key, w watch.Watch, now time.Time)
	// drop tells of the watches under keys, which their devices deleted.
	drop(keys ...watch.Key)
}

// ServeHTTP answers one request, as watchAPI says. It checks what the request is, its path, method and size, before
// who sent it, and what it asks for once its credential proves who did.
func (a *watchAPI) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	id, isWatch := watchID(r.RequestURI)
	switch {
	case !isWatch:
		a.answer(w, http.StatusNotFound, countRequest, "")
		return
	case r.Method != http.MethodPut && r.Method != http.MethodDelete:
		w.Header().Set("Allow", "PUT, DELETE")
		a.answer(w, http.StatusMethodNotAllowed, countRequest, "")
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, a.bodyBytes))
	if _, isTooLarge := errors.AsType[*http.MaxBytesError](err); isTooLarge {
		a.answer(w, http.StatusRequestEntityTooLarge, countSize, "")
		return
	}
	if err != nil || r.Method == http.MethodDelete && len(body) > 0 {
		a.answer(w, http.StatusBadRequest, countBody, "")
		return
	}
	now, settings := a.now(), a.profile()
	owner, err := a.verify(r, body, settings.window, now)
	if err != nil {
		w.Header().Set("WWW-Authenticate", "Nostr")
		a.answer(w, http.StatusUnauthorized, countCredential, "")
		return
	}
	key := watch.Key{Owner: owner, ID: id}
	if err := key.Check(); err != nil {
		a.answer(w, http.StatusBadRequest, countBody, "not a watch's ID")
		return
	}
	if r.Method == http.MethodPut {
		a.put(w, key, body, settings.limits, now)
	} else {
		a.delete(w, key)
	}
}

// watchID reads a request's target, as its client sent it, as the path of one watch: watchPath, then the watch's ID
// as one path segment, percent-encoded, and nothing after it, no query among them. It reports false for any other.
func watchID(target string) (string, bool) {
	segment, isUnder := strings.CutPrefix(target, watchPath)
	if !isUnder || segment == "" || strings.ContainsAny(segment, "/?#") {
		return "", false
	}
	id, err := url.PathUnescape(segment)
	return id, err == nil
}

// verify checks the request's one credential, for its method, its URL (the API's origin, then the path and query as
// the client sent them) and its body, within window of now, then takes it, so it isn't taken again; and gives the key
// that signed it.
func (a *watchAPI) verify(r *http.Request, body []byte, window httpauth.Window, now time.Time) (string, error) {
	headers := r.Header.Values("Authorization")
	if len(headers) != 1 {
		return "", httpauth.NoCredential
	}
	event, err := httpauth.Verify(headers[0], httpauth.Request{Method: r.Method, URL: a.origin + r.RequestURI,
		Body: body}, window, now)
	if err != nil {
		return "", err
	}
	if !a.spent.take(event.ID, time.Unix(event.CreatedAt, 0).Add(window.Before), now) {
		return "", errTakenBefore
	}
	return event.PubKey, nil
}

// apiError is a refusal of the API's own.
type apiError string

// Error renders the refusal.
func (e apiError) Error() string { return string(e) }

// errTakenBefore is a credential the API took before.
const errTakenBefore apiError = "a credential taken before"

// put reads body as a watch, within limits at now, and keeps it under key.
func (a *watchAPI) put(w http.ResponseWriter, key watch.Key, body []byte, limits watch.Limits, now time.Time) {
	read, err := watch.Parse(body, now, limits)
	if err != nil {
		a.answer(w, http.StatusBadRequest, countBody, err.Error())
		return
	}
	switch err := a.store.Put(key, read); {
	case err == nil:
		a.events.put(key, read, now)
		a.answer(w, http.StatusNoContent, countPut, "")
	case errors.Is(err, watchstore.ErrTooMany):
		a.answer(w, http.StatusForbidden, countOwner, "")
	case errors.Is(err, watchstore.ErrFull):
		a.answer(w, http.StatusServiceUnavailable, countFull, "")
	default:
		a.failed(w, err)
	}
}

// delete deletes the watch kept under key.
func (a *watchAPI) delete(w http.ResponseWriter, key watch.Key) {
	switch err := a.store.Delete(key); {
	case err == nil:
		a.events.drop(key)
		a.answer(w, http.StatusNoContent, countDeleted, "")
	case errors.Is(err, watchstore.ErrNotFound):
		a.answer(w, http.StatusNotFound, countUnknown, "")
	default:
		a.failed(w, err)
	}
}

// failed answers a request the store failed, and logs its error, which names its journal, never a watch.
func (a *watchAPI) failed(w http.ResponseWriter, err error) {
	a.log("the store failed: " + err.Error())
	a.answer(w, http.StatusInternalServerError, countStoreFailed, "")
}

// answer counts outcome, and answers status, with text, or the status's own words when it's empty: never cached, and
// never read as anything but text.
func (a *watchAPI) answer(w http.ResponseWriter, status int, outcome, text string) {
	a.count(outcome)
	header := w.Header()
	header.Set("Cache-Control", "no-store")
	header.Set("X-Content-Type-Options", "nosniff")
	if status == http.StatusNoContent {
		w.WriteHeader(status)
		return
	}
	header.Set("Content-Type", "text/plain; charset=utf-8")
	w.WriteHeader(status)
	words := http.StatusText(status)
	if text != "" {
		words += ": " + text
	}
	_, _ = io.WriteString(w, words+"\n")
}

// spentCredentials remembers the IDs of the credentials the API has taken, each until its date leaves the window, so
// a request copied on its way can't be sent again while its credential would pass: a delete again can't remove the
// watch its owner put back, nor a put again bring back the watch its owner deleted. It holds at most most at once:
// when it's full of credentials still in their window, it forgets the one that leaves it soonest to take another, so
// it never refuses a credential it doesn't hold. Several goroutines may use it at once.
type spentCredentials struct {
	lock  sync.Mutex
	most  int
	ends  map[string]time.Time // each credential's ID remembered, and when its date leaves the window
	queue spentQueue           // the same, the soonest to leave first
}

// newSpentCredentials makes a memory of at most most credentials.
func newSpentCredentials(most int) *spentCredentials {
	return &spentCredentials{most: most, ends: map[string]time.Time{}}
}

// take remembers the credential id until ends, once it has forgotten each whose end has come by now, and reports
// whether it was new.
func (s *spentCredentials) take(id string, ends, now time.Time) bool {
	s.lock.Lock()
	defer s.lock.Unlock()
	for len(s.queue) > 0 && !s.queue[0].ends.After(now) {
		delete(s.ends, heap.Pop(&s.queue).(spentCredential).id)
	}
	if _, isSpent := s.ends[id]; isSpent {
		return false
	}
	if len(s.ends) >= s.most {
		delete(s.ends, heap.Pop(&s.queue).(spentCredential).id)
	}
	s.ends[id] = ends
	heap.Push(&s.queue, spentCredential{id: id, ends: ends})
	return true
}

// spentCredential is one credential remembered, and when its date leaves the window.
type spentCredential struct {
	id   string
	ends time.Time
}

// spentQueue is a heap of credentials remembered, the soonest to leave the window first, for container/heap.
type spentQueue []spentCredential

// Len is how many the queue holds.
func (q spentQueue) Len() int { return len(q) }

// Less puts the sooner end first.
func (q spentQueue) Less(i, j int) bool { return q[i].ends.Before(q[j].ends) }

// Swap swaps two.
func (q spentQueue) Swap(i, j int) { q[i], q[j] = q[j], q[i] }

// Push adds one at the end, for container/heap.
func (q *spentQueue) Push(x any) { *q = append(*q, x.(spentCredential)) }

// Pop takes the last one off, for container/heap.
func (q *spentQueue) Pop() any {
	old := *q
	last := old[len(old)-1]
	*q = old[:len(old)-1]
	return last
}
