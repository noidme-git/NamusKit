// Package replay remembers what a server has taken, each until it expires, so nothing is taken twice: a request copied
// on its way, its credential and all, is refused when it comes again while its credential would still pass, as a
// server takes a NIP-98 credential or a BUD-11 authorization once. A Memory is keyed by whatever names one use, such as
// a credential's event ID, or an authorization's ID with the blob it was taken for.
//
// A Memory holds at most a bound of keys, so what it holds stays bounded however many come: full of keys that haven't
// expired, it forgets the one that expires soonest to take another, so it never refuses a key it doesn't hold, and the
// one it forgets could be taken again until it expires. A server gives it room for every key it takes within the
// longest life a key has.
//
// It works in memory, with no I/O and no clock: the time comes in as a value. So a server started again remembers
// nothing it took before it stopped, and could take each of those once more until it expires. Several goroutines may
// use a Memory at once.
//
// Level: molecule.
package replay

import (
	"container/heap"
	"sync"
	"time"
)

// Memory remembers the keys taken, each until it expires, at most a bound of them at once. New makes one.
type Memory[K comparable] struct {
	lock    sync.Mutex
	most    int
	expires map[K]time.Time // each key held, and when it expires
	queue   expiryQueue[K]  // the same keys, the soonest to expire first
}

// New makes a memory that holds at most most keys at once; a most below 1 holds one.
func New[K comparable](most int) *Memory[K] {
	return &Memory[K]{most: max(most, 1), expires: map[K]time.Time{}}
}

// Has reports whether the memory holds k at now: taken, and not expired by now.
func (m *Memory[K]) Has(k K, now time.Time) bool {
	m.lock.Lock()
	defer m.lock.Unlock()
	expires, isHeld := m.expires[k]
	return isHeld && expires.After(now)
}

// Take holds k until expires, once it has forgotten every key that has expired by now, and reports whether k was new:
// false when the memory holds k already, which it keeps as it was. A key expires at its time, and from then may be
// taken again. Full of keys that haven't expired, the memory forgets the one that expires soonest to make room.
func (m *Memory[K]) Take(k K, expires, now time.Time) bool {
	m.lock.Lock()
	defer m.lock.Unlock()
	for len(m.queue) > 0 && !m.queue[0].expires.After(now) {
		delete(m.expires, heap.Pop(&m.queue).(held[K]).key)
	}
	if _, isHeld := m.expires[k]; isHeld {
		return false
	}
	if len(m.expires) >= m.most {
		delete(m.expires, heap.Pop(&m.queue).(held[K]).key)
	}
	m.expires[k] = expires
	heap.Push(&m.queue, held[K]{key: k, expires: expires})
	return true
}

// held is one key the memory holds, and when it expires.
type held[K comparable] struct {
	key     K
	expires time.Time
}

// expiryQueue is a heap of the keys held, the soonest to expire first, for container/heap.
type expiryQueue[K comparable] []held[K]

// Len is how many keys the queue holds.
func (q expiryQueue[K]) Len() int { return len(q) }

// Less puts the sooner expiry first.
func (q expiryQueue[K]) Less(i, j int) bool { return q[i].expires.Before(q[j].expires) }

// Swap swaps two keys.
func (q expiryQueue[K]) Swap(i, j int) { q[i], q[j] = q[j], q[i] }

// Push adds a key at the end, for container/heap.
func (q *expiryQueue[K]) Push(x any) { *q = append(*q, x.(held[K])) }

// Pop takes the last key off, for container/heap.
func (q *expiryQueue[K]) Pop() any {
	old := *q
	last := old[len(old)-1]
	*q = old[:len(old)-1]
	return last
}
