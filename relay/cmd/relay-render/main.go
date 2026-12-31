// Command relay-render renders the files that run an instance on its host (package render) into a folder, and prints
// how they differ from the files as they are, in another folder: so a dry run shows what a deploy of the instance
// would change, and nothing when it would change nothing. An operator's deploy step runs it as
//
//	relay-render -instance <file> -out <folder> [-against <folder>]
//
// with these flags:
//
//   - -instance names the instance file (package instance). The profiles it names are read from the file's folder,
//     by their paths in the instance, and from nowhere else: a profile reached through a link that leaves the folder
//     is refused.
//   - -out names the folder the render is written to: one that isn't there yet, which it makes with the folders on
//     its way, or an empty one. The render goes there as package render lays it out, the files the instance's host
//     gains under host/ and the tunnel's routes under tunnel/, each file with the permissions the render gives it,
//     whatever the umask.
//   - -against names a folder that holds the files as they are, laid out as a render is: an earlier render's -out, or
//     the files a host runs, gathered at their paths under host/. It may hold folders and files alone, none larger
//     than a mebibyte and none with a control character in its path, as a render does. The program prints how the
//     render differs from them, as package render's Diff gives it: a/ is the folder, b/ the render, and of a file only
//     the folder holds, such as one gathered with a host's by mistake, it prints the path and mode alone.
//
// It never copies, starts, restarts or deploys anything, and writes nothing but the render, under -out: it doesn't
// change a host, so it takes no approval (instance.Authorize), which the deploy step that copies its files takes. It
// reads the folder -against names and never writes it. It renders, and reads that folder, before it writes anything,
// so it writes nothing when it can't do both.
//
// It writes the diff alone to its standard output, and to its standard error why it failed: the instance's refusals
// or a profile's at their JSON paths, or a file's path, never what a file holds. It exits as diff does: 0 when the
// render is the same as the folder -against names, or none is named; 1 when they differ; and 2 when it can't render,
// read or write, and for a command line it can't take.
//
// Level: organism.
package main

import (
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"unicode"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
)

// usage says how the program is run.
const usage = "usage: relay-render -instance <file> -out <folder> [-against <folder>]"

// The program's exit statuses, as diff's.
const (
	same    = 0 // the render is the same as the folder it's compared with, or it's compared with none
	differs = 1 // the render differs from the folder it's compared with
	trouble = 2 // it can't render, read or write, or can't take its command line
)

// errUsage is a command line the program can't take: its message says what.
type errUsage string

// Error says what the command line lacks.
func (e errUsage) Error() string { return string(e) }

// failure is a refusal of the program's own.
type failure string

// Error says what was refused.
func (e failure) Error() string { return string(e) }

// The program's refusals of the folders it's given.
const (
	errNotEmpty failure = "the folder holds files already: name one that isn't there yet, or an empty one"
	errNotFile  failure = "isn't a folder or a file, as each a render writes is"
	errControl  failure = "has a control character in its path, as no file a render writes has"
	errTooLarge failure = "is larger than a mebibyte, as no file a render writes is"
)

// largestFile is the largest file the folder -against names may hold: far more than any file a render writes, so a
// folder named by mistake, such as a host's root, is refused at its first large file rather than read whole.
const largestFile = 1 << 20

// options are what the command line gives.
type options struct {
	instance, out, against string
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

// run runs the program args describe, writing the diff to stdout and why it failed to stderr, and returns its exit
// status.
func run(args []string, stdout, stderr io.Writer) int {
	o, err := parseOptions(args)
	if err != nil {
		fmt.Fprintf(stderr, "relay-render: %v\n%s\n", err, usage)
		return trouble
	}
	diff, err := renderInstance(o)
	if err == nil {
		_, err = stdout.Write(diff)
	}
	switch {
	case err != nil:
		fmt.Fprintf(stderr, "relay-render: %v\n", err)
		return trouble
	case len(diff) > 0:
		return differs
	}
	return same
}

// parseOptions reads the command line: -instance and -out, which it needs, and -against, which it may give.
func parseOptions(args []string) (options, error) {
	var o options
	set := flag.NewFlagSet("relay-render", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	set.StringVar(&o.instance, "instance", "", "the instance file")
	set.StringVar(&o.out, "out", "", "the folder the render is written to")
	set.StringVar(&o.against, "against", "", "the folder of the files as they are")
	if err := set.Parse(args); err != nil {
		return options{}, errUsage(err.Error())
	}
	switch {
	case set.NArg() > 0:
		return options{}, errUsage("an argument that isn't a flag")
	case o.instance == "":
		return options{}, errUsage("-instance is required")
	case o.out == "":
		return options{}, errUsage("-out is required")
	}
	return o, nil
}

// renderInstance renders the instance o names, reads the folder it's compared with, if o names one, and then writes
// the render, and gives how it differs from that folder: nothing when it's the same, or o names none.
func renderInstance(o options) ([]byte, error) {
	files, err := renderFile(o.instance)
	if err != nil {
		return nil, err
	}
	var before []render.File
	if o.against != "" {
		if before, err = readFolder(o.against); err != nil {
			return nil, fmt.Errorf("-against: %w", err)
		}
	}
	if err := writeFolder(o.out, files); err != nil {
		return nil, fmt.Errorf("-out: %w", err)
	}
	if o.against == "" {
		return nil, nil
	}
	return render.Diff(before, files), nil
}

// renderFile renders the instance in the file at path, with the profiles in the file's folder.
func renderFile(path string) ([]render.File, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	in, err := instance.Parse(data)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	folder, err := os.OpenRoot(filepath.Dir(path))
	if err != nil {
		return nil, err
	}
	defer folder.Close()
	return render.Render(in, folder.FS())
}

// readFolder reads every file under the folder at path: its path under the folder, with slashes, its permissions and
// what it holds. It refuses anything but folders and files, a file larger than largestFile, and a path with a control
// character, as no render writes them.
func readFolder(path string) ([]render.File, error) {
	root, err := os.OpenRoot(path)
	if err != nil {
		return nil, err
	}
	defer root.Close()
	folder := root.FS()
	var files []render.File
	err = fs.WalkDir(folder, ".", func(name string, entry fs.DirEntry, err error) error {
		switch {
		case err != nil:
			return err
		case strings.ContainsFunc(name, unicode.IsControl):
			return fmt.Errorf("%q %w", name, errControl)
		case entry.IsDir():
			return nil
		case !entry.Type().IsRegular():
			return fmt.Errorf("%q %w", name, errNotFile)
		}
		file, err := readFile(folder, name)
		if err != nil {
			return err
		}
		files = append(files, file)
		return nil
	})
	return files, err
}

// readFile reads the file at name in folder, refusing one that isn't a file or is larger than largestFile.
func readFile(folder fs.FS, name string) (render.File, error) {
	f, err := folder.Open(name)
	if err != nil {
		return render.File{}, err
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil {
		return render.File{}, err
	}
	if !info.Mode().IsRegular() {
		return render.File{}, fmt.Errorf("%q %w", name, errNotFile)
	}
	data, err := io.ReadAll(io.LimitReader(f, largestFile+1))
	switch {
	case err != nil:
		return render.File{}, err
	case len(data) > largestFile:
		return render.File{}, fmt.Errorf("%q %w", name, errTooLarge)
	}
	return render.File{Path: name, Mode: info.Mode().Perm(), Data: data}, nil
}

// writeFolder writes files under the folder at path, which it makes when it isn't there, each at its path with its
// permissions. It refuses a folder that holds anything already, so a render is never mixed with what was there.
func writeFolder(path string, files []render.File) error {
	if err := os.MkdirAll(path, 0o755); err != nil {
		return err
	}
	root, err := os.OpenRoot(path)
	if err != nil {
		return err
	}
	defer root.Close()
	held, err := fs.ReadDir(root.FS(), ".")
	switch {
	case err != nil:
		return err
	case len(held) > 0:
		return errNotEmpty
	}
	for _, file := range files {
		if err := writeFile(root, file); err != nil {
			return err
		}
	}
	return nil
}

// writeFile writes file in root, making the folders on its way, as a new file with the file's permissions, whatever
// the umask.
func writeFile(root *os.Root, file render.File) error {
	name := filepath.FromSlash(file.Path)
	if err := root.MkdirAll(filepath.Dir(name), 0o755); err != nil {
		return err
	}
	f, err := root.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, file.Mode.Perm())
	if err != nil {
		return err
	}
	_, err = f.Write(file.Data)
	if err == nil {
		err = f.Chmod(file.Mode.Perm())
	}
	if closed := f.Close(); err == nil {
		err = closed
	}
	return err
}
