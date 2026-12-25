// Command relay-backup backs a relay up, and restores it, with package backup: the events it keeps for good and its
// state files, sealed to an offline backup key. It reads what to back up and where from the instance file:
//
//	relay-backup make -instance <file> -strfry <program> [-strfry-config <file>] -work <folder>
//	relay-backup open -key <private half> -in <sealed backup> -out <archive>
//	relay-backup restore -instance <file> -strfry <program> [-strfry-config <file>] -archive <archive> -bans <ban list>
//		(-approved <reference> | -dry-run)
//
// make runs on the server, nightly: it exports the instance's backup kinds through strfry, copies its state files,
// seals them to the public half of the backup key the instance names, and puts the backup at the instance's target,
// a folder or storage that speaks S3's protocol, with the credentials the instance names. open runs where the private
// half is kept, off the server: it opens a backup, fetched from the target, into its archive, a tar, and writes the
// archive only when the whole backup opens. restore runs on the server with its programs stopped: it puts the
// archive's state files back and imports its events, but none the ban list at -bans bans, so no removed listing
// comes back. -bans is the instance's ban list, whose copy in the backup the import is then checked against, or a
// newer one kept elsewhere.
//
// restore never replaces a state file that's there and differs from the backup's copy: it stops before it writes
// anything, naming the file, since what was written to it since the backup, such as a ban, would be lost. To replace
// one on purpose, move it aside first. When the state files outlived the event store, move them aside, give the ban
// list among them as -bans, and move them back once the restore is done; a newer ban list kept elsewhere goes to the
// instance's path the same way, or the relay starts again enforcing the backup's older one.
//
// restore changes the server, so it runs only with -approved, where the OK for it is written (a note's path and line,
// or a date and the words), which it logs, or as a dry run, -dry-run, which checks the archive, the state files and
// the ban list, and logs what a restore would import, leave out and put back, writing nothing. make and open take no
// approval: make is the scheduled job the instance's backup asks for, and open writes only a new file of its own.
//
// It writes counts to standard error, and for a restore the ban list its import was checked against, the backup's
// copy or the list at -bans, never an event, a file's contents or a key. It exits 0 when it's done, 1 when it fails,
// and 2 for a command it can't run as given.
//
// Level: organism.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// usage says how the program is run.
const usage = `usage:
  relay-backup make -instance <file> -strfry <program> [-strfry-config <file>] -work <folder>
  relay-backup open -key <private half> -in <sealed backup> -out <archive>
  relay-backup restore -instance <file> -strfry <program> [-strfry-config <file>] -archive <archive> -bans <ban list>
    (-approved <reference> | -dry-run)`

// errUsage is a command run with what it can't take: its message says what.
type errUsage string

func (e errUsage) Error() string { return string(e) }

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	status := run(ctx, os.Args[1:], os.Stdout, os.Stderr, time.Now)
	stop()
	os.Exit(status)
}

// run runs the command args give, on the clock now, and returns its exit status.
func run(ctx context.Context, args []string, stdout, stderr io.Writer, now func() time.Time) int {
	log := func(line string) { fmt.Fprintln(stderr, "relay-backup: "+line) }
	var err error
	switch {
	case len(args) == 0:
		err = errUsage("no command")
	case args[0] == "make":
		err = makeBackup(ctx, args[1:], now, log)
	case args[0] == "open":
		err = openBackup(args[1:])
	case args[0] == "restore":
		err = restoreBackup(ctx, args[1:], now, log)
	default:
		err = errUsage("an unknown command")
	}
	var wrongUse errUsage
	switch {
	case errors.As(err, &wrongUse):
		fmt.Fprintf(stderr, "relay-backup: %v\n%s\n", err, usage)
		return 2
	case err != nil:
		log(err.Error())
		return 1
	}
	return 0
}

// flags reads a command's flags from args, as a FlagSet that reports nothing itself: a flag it doesn't know is a
// usage error.
func flags(name string, args []string, define func(*flag.FlagSet)) error {
	set := flag.NewFlagSet(name, flag.ContinueOnError)
	set.SetOutput(io.Discard)
	define(set)
	if err := set.Parse(args); err != nil {
		return errUsage(name + ": " + err.Error())
	}
	if set.NArg() > 0 {
		return errUsage(name + ": an argument that isn't a flag")
	}
	return nil
}

// required refuses a flag left empty.
func required(command string, values map[string]string) error {
	for _, name := range []string{"-instance", "-strfry", "-work", "-key", "-in", "-out", "-archive", "-bans"} {
		if value, asked := values[name]; asked && value == "" {
			return errUsage(command + ": " + name + " is required")
		}
	}
	return nil
}

// readBackup reads the instance file at path, and gives it with its backup, which it must have.
func readBackup(command, path string) (instance.Instance, *instance.Backup, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return instance.Instance{}, nil, err
	}
	read, err := instance.Parse(data)
	if err != nil {
		return instance.Instance{}, nil, fmt.Errorf("%s: %w", path, err)
	}
	if read.Backup == nil {
		return instance.Instance{}, nil, errUsage(command + ": the instance names no backup")
	}
	return read, read.Backup, nil
}

// makeBackup is the make command.
func makeBackup(ctx context.Context, args []string, now func() time.Time, log func(string)) error {
	var instanceFile, strfry, strfryConfig, work string
	err := flags("make", args, func(set *flag.FlagSet) {
		set.StringVar(&instanceFile, "instance", "", "the instance file")
		set.StringVar(&strfry, "strfry", "", "strfry's program, by its full path")
		set.StringVar(&strfryConfig, "strfry-config", "", "strfry's configuration file")
		set.StringVar(&work, "work", "", "a folder for the files a backup is made from")
	})
	if err == nil {
		err = required("make", map[string]string{"-instance": instanceFile, "-strfry": strfry, "-work": work})
	}
	if err != nil {
		return err
	}
	read, settings, err := readBackup("make", instanceFile)
	if err != nil {
		return err
	}
	scope := read.Scope("", nil)
	key, err := keyfile.Load(scope, settings.Key)
	if err != nil {
		return err
	}
	target, err := targetOf(scope, settings, now)
	if err != nil {
		return err
	}
	_, err = backup.Make(ctx, backup.Options{
		Events: backup.Strfry{Binary: strfry, Config: strfryConfig},
		Kinds:  settings.Kinds,
		Files:  settings.Files,
		Key:    key,
		Target: target,
		Work:   work,
		Now:    now,
		Log:    log,
	})
	return err
}

// targetOf is the target the instance's backup names: its folder, or its storage, with the credentials it names.
func targetOf(scope config.Scope, settings *instance.Backup, now func() time.Time) (backup.Target, error) {
	if filepath.IsAbs(settings.Target) {
		return backup.Folder{Path: settings.Target}, nil
	}
	if settings.Credentials == (config.Secret{}) {
		return nil, errors.New("storage at a link needs the credentials the instance's backup names")
	}
	credentials, err := keyfile.Load(scope, settings.Credentials)
	if err != nil {
		return nil, err
	}
	client := &http.Client{Transport: &http.Transport{
		Proxy:                 http.ProxyFromEnvironment,
		TLSHandshakeTimeout:   30 * time.Second,
		ResponseHeaderTimeout: 5 * time.Minute,
		IdleConnTimeout:       time.Minute,
	}}
	return backup.NewS3(settings.Target, credentials, client, now)
}

// openBackup is the open command.
func openBackup(args []string) error {
	var keyPath, in, out string
	err := flags("open", args, func(set *flag.FlagSet) {
		set.StringVar(&keyPath, "key", "", "the file that holds the backup key's private half")
		set.StringVar(&in, "in", "", "the sealed backup, its file named as at the target")
		set.StringVar(&out, "out", "", "the archive to write, a file that isn't there yet")
	})
	if err == nil {
		err = required("open", map[string]string{"-key": keyPath, "-in": in, "-out": out})
	}
	if err != nil {
		return err
	}
	absolute, err := filepath.Abs(keyPath)
	if err != nil {
		return err
	}
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:backup-key")); err != nil {
		return err
	}
	key, err := keyfile.Load(config.Scope{Secrets: map[string]string{"backup-key": absolute}}, secret)
	if err != nil {
		return err
	}
	sealed, err := os.Open(in)
	if err != nil {
		return err
	}
	defer sealed.Close()
	archive, err := os.OpenFile(out, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	err = backup.Open(key, filepath.Base(in), sealed, archive)
	if err == nil {
		err = archive.Sync()
	}
	if closeErr := archive.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		os.Remove(out)
	}
	return err
}

// restoreBackup is the restore command.
func restoreBackup(ctx context.Context, args []string, now func() time.Time, log func(string)) error {
	var instanceFile, strfry, strfryConfig, archivePath, bans, approved string
	var dryRun bool
	err := flags("restore", args, func(set *flag.FlagSet) {
		set.StringVar(&instanceFile, "instance", "", "the instance file")
		set.StringVar(&strfry, "strfry", "", "strfry's program, by its full path")
		set.StringVar(&strfryConfig, "strfry-config", "", "strfry's configuration file")
		set.StringVar(&archivePath, "archive", "", "the archive open wrote")
		set.StringVar(&bans, "bans", "", "the ban list the import is checked against, by its full path")
		set.StringVar(&approved, "approved", "", "where the OK for the restore is written")
		set.BoolVar(&dryRun, "dry-run", false, "check and count, and write nothing")
	})
	if err == nil {
		err = required("restore", map[string]string{"-instance": instanceFile, "-strfry": strfry,
			"-archive": archivePath, "-bans": bans})
	}
	if err != nil {
		return err
	}
	approval, err := instance.Authorize(approved, dryRun)
	if err != nil {
		return errUsage("restore: " + err.Error())
	}
	_, settings, err := readBackup("restore", instanceFile)
	if err != nil {
		return err
	}
	archive, err := os.Open(archivePath)
	if err != nil {
		return err
	}
	defer archive.Close()
	if !dryRun {
		log("restore approved " + approval.String())
	}
	_, err = backup.Restore(ctx, backup.RestoreOptions{
		Archive: archive,
		Events:  backup.Strfry{Binary: strfry, Config: strfryConfig},
		Files:   settings.Files,
		Bans:    bans,
		Now:     now,
		Log:     log,
		DryRun:  dryRun,
	})
	return err
}
