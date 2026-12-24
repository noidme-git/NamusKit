package contracttest

import (
	"context"
	"slices"
	"sync"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// Classifier is a fake contract.Classifier. It records each blob it's asked about, as "classifier", and answers as
// Answer says.
type Classifier struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Check's answer for a blob; nil finds every blob clean. A test that scripts answers in turn counts
	// its calls in its own closure.
	Answer func(blob contract.BlobRef) (contract.SafetyVerdict, error)

	lock    sync.Mutex
	checked []contract.BlobRef
}

// Check records blob, then returns ctx's error when ctx has ended, or else Answer's verdict.
func (c *Classifier) Check(ctx context.Context, blob contract.BlobRef) (contract.SafetyVerdict, error) {
	c.Calls.record("classifier", "Check")
	c.lock.Lock()
	c.checked = append(c.checked, blob)
	c.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return contract.SafetyVerdict{}, err
	}
	if c.Answer == nil {
		return contract.SafetyVerdict{State: contract.SafetyClean}, nil
	}
	return c.Answer(blob)
}

// Checked returns the blobs Check was asked about, in order.
func (c *Classifier) Checked() []contract.BlobRef {
	c.lock.Lock()
	defer c.lock.Unlock()
	return slices.Clone(c.checked)
}

// CachePurger is a fake contract.CachePurger. It records each list of URLs it's asked to purge, as "purger", and
// answers as Answer says.
type CachePurger struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Purge's answer for a list of URLs; nil purges every list.
	Answer func(urls []string) error

	lock   sync.Mutex
	purged [][]string
}

// Purge records a copy of urls, then returns ctx's error when ctx has ended, or else Answer's.
func (p *CachePurger) Purge(ctx context.Context, urls []string) error {
	p.Calls.record("purger", "Purge")
	p.lock.Lock()
	p.purged = append(p.purged, slices.Clone(urls))
	p.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	if p.Answer == nil {
		return nil
	}
	return p.Answer(urls)
}

// Purged returns the lists of URLs Purge was asked to purge, in order.
func (p *CachePurger) Purged() [][]string {
	p.lock.Lock()
	defer p.lock.Unlock()
	purged := make([][]string, len(p.purged))
	for index, urls := range p.purged {
		purged[index] = slices.Clone(urls)
	}
	return purged
}

// PushProvider is a fake contract.PushProvider. It records each push it's handed, as "provider", and answers as
// Answer says.
type PushProvider struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Send's answer for a push; nil accepts every push.
	Answer func(n contract.Notification) (contract.PushResult, error)

	lock sync.Mutex
	sent []contract.Notification
}

// Send records a copy of n, then returns ctx's error when ctx has ended, or else Answer's result.
func (p *PushProvider) Send(ctx context.Context, n contract.Notification) (contract.PushResult, error) {
	p.Calls.record("provider", "Send")
	p.lock.Lock()
	kept := n
	kept.Payload = slices.Clone(n.Payload)
	p.sent = append(p.sent, kept)
	p.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return contract.PushResult{}, err
	}
	if p.Answer == nil {
		return contract.PushResult{Outcome: contract.PushAccepted}, nil
	}
	return p.Answer(n)
}

// Sent returns the pushes Send was handed, in order.
func (p *PushProvider) Sent() []contract.Notification {
	p.lock.Lock()
	defer p.lock.Unlock()
	sent := make([]contract.Notification, len(p.sent))
	for index, n := range p.sent {
		sent[index] = n
		sent[index].Payload = slices.Clone(n.Payload)
	}
	return sent
}

// Step is a fake contract.Step. It counts its runs, records each under its StepName, and answers as Answer says.
type Step struct {
	// StepName is the step's name, which Name returns and Calls records it under.
	StepName string
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Run's answer for its run, counted from 1; nil succeeds every time. A step that fails on its
	// first run and succeeds on the next stands for a crash and a resume.
	Answer func(run int) error

	lock sync.Mutex
	runs int
}

// Name returns StepName.
func (s *Step) Name() string {
	return s.StepName
}

// Run counts and records the run, then returns ctx's error when ctx has ended, or else Answer's.
func (s *Step) Run(ctx context.Context) error {
	s.Calls.record(s.StepName, "Run")
	s.lock.Lock()
	s.runs++
	run := s.runs
	s.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	if s.Answer == nil {
		return nil
	}
	return s.Answer(run)
}

// Runs returns how many times Run was called.
func (s *Step) Runs() int {
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.runs
}
