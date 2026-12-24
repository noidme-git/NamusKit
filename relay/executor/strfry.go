package executor

import (
	"bytes"
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

const (
	// ErrStrfry is a strfry command that didn't start, or exited with a failure. The error that wraps it names the
	// command and gives its status, never what it was given or what it wrote.
	ErrStrfry Error = "executor: a strfry command failed"
	// ErrNotOneLine is an event to import that isn't one line, as strfry import reads one event a line: no bytes at
	// all, or JSON with a line break between its parts.
	ErrNotOneLine Error = "executor: an event to import that isn't one line"
	// ErrUnbounded is a filter to delete by that names no event, no author and no tag's value, so it would take every
	// author's events of its kinds or its dates, or the whole store.
	ErrUnbounded Error = "executor: a filter to delete by that names no event, author or tag value"
)

// strfryWaitDelay is how long a strfry command's input may stay open after the command has exited or been killed,
// held by a process it started, before Strfry closes it.
const strfryWaitDelay = 5 * time.Second

// StrfryOptions say how Strfry runs its commands.
type StrfryOptions struct {
	// Env is the commands' environment, each "NAME=value"; nil means an empty one, so they inherit nothing from the
	// program.
	Env []string
	// Dir is the folder the commands run in; empty means the program's own.
	Dir string
}

// Strfry is a relay's own store as strfry's commands change it, beside the relay: the Relay target of a relay that
// runs strfry. Each call runs the command once, never through a shell: the binary, its fixed arguments, then strfry's
// own command and its arguments, so what a filter names reaches strfry as text, one argument. A command's standard
// output and error are dropped, its environment is StrfryOptions' alone, and the context ending kills it. Several
// goroutines may use it at once.
type Strfry struct {
	command []string
	opts    StrfryOptions
}

// NewStrfry makes a Strfry that runs command: the binary's absolute path and the arguments it takes before each of
// strfry's own commands, such as the relay's configuration, "--config=/etc/strfry.conf". It returns ErrOptions with no
// command, or a binary whose path isn't absolute, which would be looked for on the program's PATH.
func NewStrfry(command []string, opts StrfryOptions) (*Strfry, error) {
	if len(command) == 0 || !filepath.IsAbs(command[0]) {
		return nil, ErrOptions
	}
	opts.Env = append([]string{}, opts.Env...)
	return &Strfry{command: slices.Clone(command), opts: opts}, nil
}

// Delete deletes every event filter takes from the store, as Relay says, by running strfry delete: the command,
// then "delete" and "--filter=" followed by the filter as NIP-01's JSON, as nostr.Filter writes it, in one argument.
// It refuses for good (ErrFinal), running nothing, a filter that names no event, no author and no tag's value
// (ErrUnbounded), and with the filter's own strict.Errors, one that doesn't write as NIP-01's JSON.
func (s *Strfry) Delete(ctx context.Context, filter nostr.Filter) error {
	if !isBounded(filter) {
		return final(ErrUnbounded)
	}
	written, err := filter.MarshalJSON()
	if err != nil {
		return final(err)
	}
	return s.run(ctx, nil, "delete", "--filter="+string(written))
}

// isBounded reports whether filter names an event, an author or a tag's value, which bound what it takes.
func isBounded(filter nostr.Filter) bool {
	if len(filter.IDs) > 0 || len(filter.Authors) > 0 {
		return true
	}
	for _, values := range filter.Tags {
		if len(values) > 0 {
			return true
		}
	}
	return false
}

// Import adds the event raw holds to the store, as Relay says, by running strfry import with raw, as it is, and a
// newline on its standard input: strfry checks the event and keeps it as its author signed it. It refuses for good,
// running nothing, raw that's empty or holds a line break (ErrNotOneLine, wrapped in ErrFinal).
func (s *Strfry) Import(ctx context.Context, raw []byte) error {
	if len(raw) == 0 || bytes.ContainsAny(raw, "\n\r") {
		return final(ErrNotOneLine)
	}
	return s.run(ctx, append(slices.Clone(raw), '\n'), "import")
}

// run runs the command with args after its own and input on its standard input, or nothing for nil. It returns
// ctx's error when ctx has ended, running nothing then, or once it has killed the command.
func (s *Strfry) run(ctx context.Context, input []byte, args ...string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	command := exec.CommandContext(ctx, s.command[0], append(slices.Clone(s.command[1:]), args...)...)
	command.Env, command.Dir, command.WaitDelay = s.opts.Env, s.opts.Dir, strfryWaitDelay
	if input != nil {
		command.Stdin = bytes.NewReader(input)
	}
	if err := command.Run(); err != nil {
		if ctxErr := ctx.Err(); ctxErr != nil {
			return ctxErr
		}
		return fmt.Errorf("%w: strfry %s: %w", ErrStrfry, args[0], err)
	}
	return nil
}
