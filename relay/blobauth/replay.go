package blobauth

import (
	"container/heap"
	"sync"
	"time"
)

// use is one use of an authorization a server accepted: its ID, and the blob the request it was accepted for names,
// empty for a request that names none, such as a list. An authorization that names several blobs has a use for each.
type use struct {
	id   string
	blob string
}

// memory is the uses of the authorizations a server has accepted, each until its authorization expires, so that
// none is accepted twice: at most most at once. Several goroutines may use it at once.
type memory struct {
	lock     sync.Mutex
	most     int
	expiries map[use]time.Time // each use remembered, and when its authorization expires
	queue    expiryQueue       // the same uses, the soonest to expire first
}

// newMemory makes a memory that holds at most most uses.
func newMemory(most int) *memory {
	return &memory{most: most, expiries: map[use]time.Time{}}
}

// has reports whether the memory holds u.
func (m *memory) has(u use) bool {
	m.lock.Lock()
	defer m.lock.Unlock()
	_, found := m.expiries[u]
	return found
}

// remember holds u until expires, once it has forgotten every use that has expired at now. It returns Replayed when
// it holds u already. When it's full of uses that haven't expired, it forgets the one that expires soonest to make
// room, so it never refuses a use it doesn't hold.
func (m *memory) remember(u use, expires, now time.Time) error {
	m.lock.Lock()
	defer m.lock.Unlock()
	for len(m.queue) > 0 && !m.queue[0].expires.After(now) {
		delete(m.expiries, heap.Pop(&m.queue).(remembered).use)
	}
	if _, found := m.expiries[u]; found {
		return Replayed
	}
	if len(m.expiries) >= m.most {
		delete(m.expiries, heap.Pop(&m.queue).(remembered).use)
	}
	m.expiries[u] = expires
	heap.Push(&m.queue, remembered{use: u, expires: expires})
	return nil
}

// remembered is one use the memory holds, and when its authorization expires.
type remembered struct {
	use     use
	expires time.Time
}

// expiryQueue is a heap of remembered uses, the soonest to expire first, for container/heap.
type expiryQueue []remembered

// Len is the uses the queue holds.
func (q expiryQueue) Len() int { return len(q) }

// Less puts the sooner expiry first.
func (q expiryQueue) Less(i, j int) bool { return q[i].expires.Before(q[j].expires) }

// Swap swaps two uses.
func (q expiryQueue) Swap(i, j int) { q[i], q[j] = q[j], q[i] }

// Push adds a use at the end, for container/heap.
func (q *expiryQueue) Push(x any) { *q = append(*q, x.(remembered)) }

// Pop takes the last use off, for container/heap.
func (q *expiryQueue) Pop() any {
	old := *q
	last := old[len(old)-1]
	*q = old[:len(old)-1]
	return last
}
