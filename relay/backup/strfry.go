package backup

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
)

// ErrExport is an export of the event store's that failed: its program exited with an error, or gave a line that
// isn't an event. Its error says which, by the exit status or the line's number, never by the line.
const ErrExport Error = "backup: the event store's export failed"

// longestLine is the longest line an export may give: far more than any event a relay takes.
const longestLine = 4 << 20

// Strfry runs strfry, the relay's event store, through its own program: Binary is the program's full path, and
// Config its configuration file's, or empty for the program's default. It runs the program with fixed arguments,
// never through a shell, and passes a filter as one argument of JSON.
type Strfry struct {
	// Binary is the full path of strfry's program.
	Binary string
	// Config is the full path of the configuration file the program reads, or empty for its default.
	Config string
}

// check refuses a program not named by its full path, so a backup never runs whatever a search of PATH finds.
func (s Strfry) check() error {
	if !filepath.IsAbs(s.Binary) {
		return fmt.Errorf("%w: strfry's program isn't named by its full path", ErrOptions)
	}
	return nil
}

// command is the program run with its configuration, then args.
func (s Strfry) command(ctx context.Context, args ...string) *exec.Cmd {
	if s.Config != "" {
		args = append([]string{"--config=" + s.Config}, args...)
	}
	return exec.CommandContext(ctx, s.Binary, args...)
}

// scan runs strfry's scan of the events of kinds, and gives each line it prints to each, in order, without its
// newline. It stops at the first error each returns, which it returns.
func (s Strfry) scan(ctx context.Context, kinds []int, each func(line []byte) error) error {
	filter, err := json.Marshal(struct {
		Kinds []int `json:"kinds"`
	}{kinds})
	if err != nil {
		return err
	}
	ctx, stop := context.WithCancel(ctx)
	defer stop()
	cmd := s.command(ctx, "scan", string(filter))
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("%w: %v", ErrExport, err)
	}
	lines := bufio.NewScanner(out)
	lines.Buffer(make([]byte, 64<<10), longestLine)
	number := 0
	for lines.Scan() {
		number++
		if err := each(lines.Bytes()); err != nil {
			stop()
			cmd.Wait()
			return fmt.Errorf("line %d: %w", number, err)
		}
	}
	if err := lines.Err(); err != nil {
		stop()
		cmd.Wait()
		if errors.Is(err, bufio.ErrTooLong) {
			return fmt.Errorf("%w: line %d is longer than any event", ErrExport, number+1)
		}
		return fmt.Errorf("%w: %v", ErrExport, err)
	}
	if err := cmd.Wait(); err != nil {
		return fmt.Errorf("%w: %v", ErrExport, err)
	}
	return nil
}

// ErrImport is an import into the event store that failed: its program exited with an error. Its error gives the
// exit status, never what the program printed.
const ErrImport Error = "backup: the event store's import failed"

// importEvents runs strfry's import, and gives it the lines write writes, one event a line.
func (s Strfry) importEvents(ctx context.Context, write func(to io.Writer) error) error {
	ctx, stop := context.WithCancel(ctx)
	defer stop()
	cmd := s.command(ctx, "import")
	in, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("%w: %v", ErrImport, err)
	}
	buffered := bufio.NewWriter(in)
	err = write(buffered)
	if err == nil {
		err = buffered.Flush()
	}
	if closeErr := in.Close(); err == nil {
		err = closeErr
	}
	waited := cmd.Wait()
	if waited != nil {
		return fmt.Errorf("%w: %v", ErrImport, waited)
	}
	return err
}
