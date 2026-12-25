package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"sync"
	"testing"
	"testing/iotest"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// gatedStore is a store in memory whose uploads, when the server first reads one back to check it, say so on checking
// and wait until open closes.
type gatedStore struct {
	blobstoretest.Store
	checking chan struct{}
	open     chan struct{}
}

func (s *gatedStore) Create() (blobstore.Upload, error) {
	upload, err := s.Store.Create()
	if err != nil {
		return nil, err
	}
	return &gatedUpload{Upload: upload, store: s}, nil
}

// gatedUpload is an upload to a gatedStore.
type gatedUpload struct {
	blobstore.Upload
	store *gatedStore
	once  sync.Once
}

func (u *gatedUpload) ReadAt(p []byte, offset int64) (int, error) {
	u.once.Do(func() {
		u.store.checking <- struct{}{}
		<-u.store.open
	})
	return u.Upload.ReadAt(p, offset)
}

// failingStore is a store in memory whose uploads fail to write, or to read back, with the errors it's given, as a
// full or broken disk does.
type failingStore struct {
	blobstoretest.Store
	write, readBack error
}

func (s *failingStore) Create() (blobstore.Upload, error) {
	upload, err := s.Store.Create()
	if err != nil {
		return nil, err
	}
	return &failingUpload{Upload: upload, store: s}, nil
}

// failingUpload is an upload to a failingStore.
type failingUpload struct {
	blobstore.Upload
	store *failingStore
}

func (u *failingUpload) Write(p []byte) (int, error) {
	if u.store.write != nil {
		return 0, u.store.write
	}
	return u.Upload.Write(p)
}

func (u *failingUpload) ReadAt(p []byte, offset int64) (int, error) {
	if u.store.readBack != nil {
		return 0, u.store.readBack
	}
	return u.Upload.ReadAt(p, offset)
}

// watchedBody is a request's body that closes read once its last byte has been read.
type watchedBody struct {
	data *bytes.Reader
	read chan struct{}
	once sync.Once
}

func (b *watchedBody) Read(p []byte) (int, error) {
	n, err := b.data.Read(p)
	if b.data.Len() == 0 {
		b.once.Do(func() { close(b.read) })
	}
	return n, err
}

// TestChecksAFewUploadsAtOnce: the server checks a few uploads against their namespace's rules at once, whatever
// their keys and networks, which bounds the memory checks take: each upload's bytes arrive first, outside the checks,
// so an upload whose bytes have all arrived while every check is busy waits for one to end, and one whose client
// leaves while it waits is answered without being checked.
func TestChecksAFewUploadsAtOnce(t *testing.T) {
	store := &gatedStore{checking: make(chan struct{}, ruleChecksAtOnce+1), open: make(chan struct{})}
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: publicImages(), store: store})
	open := sync.OnceFunc(func() { close(store.open) })
	var answering sync.WaitGroup
	t.Cleanup(func() {
		open()
		answering.Wait()
	})
	// uploadFrom sends data from a home network of its own, the nth, until ctx ends, and gives its answer.
	uploadFrom := func(ctx context.Context, data []byte, n int) (<-chan *http.Response, <-chan struct{}) {
		body := &watchedBody{data: bytes.NewReader(data), read: make(chan struct{})}
		r := request(http.MethodPut, "/upload", nil, "X-SHA-256", hashOf(data), "Authorization",
			authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data))).WithContext(ctx)
		r.Body, r.ContentLength = io.NopCloser(body), int64(len(data))
		home := netip.AddrFrom16([16]byte{0x20, 0x01, 0x0d, 0xb8, 0, byte(n), 15: 1})
		r.RemoteAddr = netip.AddrPortFrom(home, 41000).String()
		answers := make(chan *http.Response, 1)
		answering.Go(func() { answers <- f.do(r) })
		return answers, body.read
	}

	var checked []<-chan *http.Response
	for n := range ruleChecksAtOnce {
		answers, _ := uploadFrom(context.Background(), photo(t, byte(50+n)), n)
		checked = append(checked, answers)
	}
	for range ruleChecksAtOnce {
		select {
		case <-store.checking:
		case <-time.After(10 * time.Second):
			t.Fatal("the server never checked the uploads its checks have room for")
		}
	}
	ctx, leave := context.WithCancel(context.Background())
	defer leave()
	waiting, read := uploadFrom(ctx, photo(t, 60), ruleChecksAtOnce)
	select {
	case <-read:
	case <-time.After(10 * time.Second):
		t.Fatal("an upload's bytes didn't arrive while every check was busy")
	}
	leave()
	select {
	case answer := <-waiting:
		wantRefusal(t, answer, http.StatusBadRequest, nostr.CodeInvalid, "")
	case <-time.After(10 * time.Second):
		t.Fatal("an upload whose client left while every check was busy was never answered")
	}
	open()
	for _, answers := range checked {
		if answer := <-answers; answer.StatusCode != http.StatusCreated {
			t.Errorf("a checked upload answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
		}
	}
	select {
	case <-store.checking:
		t.Error("the server checked the upload whose client left")
	default:
	}
}

// TestUploadTellsTheClientsFailureFromTheServers: an upload whose body ends before its Content-Length, as when its
// client stops sending, is refused as the client's, with 400; one the store fails to keep, or to read back for its
// check, is the server's failure, with 500; and the store keeps none of them.
func TestUploadTellsTheClientsFailureFromTheServers(t *testing.T) {
	data := photo(t, 90)
	tests := []struct {
		name   string
		store  *failingStore
		body   io.Reader
		status int
		code   nostr.Code
	}{
		{"a body shorter than its length", &failingStore{}, bytes.NewReader(data[:len(data)/2]),
			http.StatusBadRequest, nostr.CodeInvalid},
		{"a body its client cut off", &failingStore{},
			io.MultiReader(bytes.NewReader(data[:64]), iotest.ErrReader(io.ErrUnexpectedEOF)), http.StatusBadRequest,
			nostr.CodeInvalid},
		{"a store that can't write", &failingStore{write: errors.New("the disk is full")}, bytes.NewReader(data),
			http.StatusInternalServerError, nostr.CodeError},
		{"a store that can't read the bytes back", &failingStore{readBack: errors.New("the disk is broken")},
			bytes.NewReader(data), http.StatusInternalServerError, nostr.CodeError},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: publicImages(), store: tc.store})
			r := request(http.MethodPut, "/upload", nil, "X-SHA-256", hashOf(data), "Authorization",
				authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data)))
			r.Body, r.ContentLength = io.NopCloser(tc.body), int64(len(data))
			wantRefusal(t, f.do(r), tc.status, tc.code, "")
			if f.only().holds(hashOf(data)) {
				t.Error("the store holds the blob after a refusal")
			}
		})
	}
}
