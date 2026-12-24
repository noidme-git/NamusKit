package blobauth

import (
	"container/heap"
	"sync"
	"time"
)

// memory is the IDs of the authorizations a server has accepted, each until it expires, so that none is accepted
// twice: at most most at once. Several goroutines may use it at once.
type memory struct {
	lock     sync.Mutex
	most     int
	expiries map[string]time.Time // each ID remembered, and when its authorization expires
	queue    expiryQueue          // the same IDs, the soonest to expire first
}

// newMemory makes a memory that holds at most most IDs.
func newMemory(most int) *memory {
	return &memory{most: most, expiries: map[string]time.Time{}}
}

// has reports whether the memory holds id.
func (m *memory) has(id string) bool {
	m.lock.Lock()
	defer m.lock.Unlock()
	_, found := m.expiries[id]
	return found
}

// remember holds id until expires, once it has forgotten every ID that has expired at now. It returns Replayed when
// it holds id already. When it's full of IDs that haven't expired, it forgets the one that expires soonest to make
// room, so it never refuses an ID it doesn't hold.
func (m *memory) remember(id string, expires, now time.Time) error {
	m.lock.Lock()
	defer m.lock.Unlock()
	for len(m.queue) > 0 && !m.queue[0].expires.After(now) {
		delete(m.expiries, heap.Pop(&m.queue).(remembered).id)
	}
	if _, found := m.expiries[id]; found {
		return Replayed
	}
	if len(m.expiries) >= m.most {
		delete(m.expiries, heap.Pop(&m.queue).(remembered).id)
	}
	m.expiries[id] = expires
	heap.Push(&m.queue, remembered{id: id, expires: expires})
	return nil
}

// remembered is one ID the memory holds, and when its authorization expires.
type remembered struct {
	id      string
	expires time.Time
}

// expiryQueue is a heap of remembered IDs, the soonest to expire first, for container/heap.
type expiryQueue []remembered

// Len is the IDs the queue holds.
func (q expiryQueue) Len() int { return len(q) }

// Less puts the sooner expiry first.
func (q expiryQueue) Less(i, j int) bool { return q[i].expires.Before(q[j].expires) }

// Swap swaps two IDs.
func (q expiryQueue) Swap(i, j int) { q[i], q[j] = q[j], q[i] }

// Push adds an ID at the end, for container/heap.
func (q *expiryQueue) Push(x any) { *q = append(*q, x.(remembered)) }

// Pop takes the last ID off, for container/heap.
func (q *expiryQueue) Pop() any {
	old := *q
	last := old[len(old)-1]
	*q = old[:len(old)-1]
	return last
}
