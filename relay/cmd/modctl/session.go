package main

import (
	"context"
	"io"
	"os/exec"
)

// dialer opens a session with the worker's staff channel by command, the configuration's ssh command: the stream the
// session's requests go to and its answers come from, whose Close ends the session and gives how it ended.
type dialer func(ctx context.Context, command []string) (io.ReadWriteCloser, error)

// sshDial is the dialer that runs the ssh command as a process: its standard input takes the session's requests, its
// standard output gives the answers, and its standard error goes to stderr, so the member reads ssh's own words. The
// session's Close ends the process's input, as a session ends, and waits for it to exit; ctx's end kills it.
func sshDial(stderr io.Writer) dialer {
	return func(ctx context.Context, command []string) (io.ReadWriteCloser, error) {
		process := exec.CommandContext(ctx, command[0], command[1:]...)
		process.Stderr = stderr
		requests, err := process.StdinPipe()
		if err != nil {
			return nil, err
		}
		answers, err := process.StdoutPipe()
		if err == nil {
			err = process.Start()
		}
		if err != nil {
			_ = requests.Close()
			return nil, err
		}
		return sshSession{process: process, requests: requests, answers: answers}, nil
	}
}

// sshSession is a session the ssh command carries, as sshDial runs it.
type sshSession struct {
	process  *exec.Cmd
	requests io.WriteCloser
	answers  io.Reader
}

// Read reads the session's answers, from the process's standard output.
func (s sshSession) Read(p []byte) (int, error) {
	return s.answers.Read(p)
}

// Write sends the session's requests, to the process's standard input.
func (s sshSession) Write(p []byte) (int, error) {
	return s.requests.Write(p)
}

// Close ends the process's input and waits for it to exit, giving how it ended when it didn't end well.
func (s sshSession) Close() error {
	err := s.requests.Close()
	if waitErr := s.process.Wait(); waitErr != nil {
		err = waitErr
	}
	return err
}

// lazySession is a session with the worker that opens as the client sends its first request, so a command whose
// request the client refuses itself, or can't sign, opens none.
type lazySession struct {
	open   func() (io.ReadWriteCloser, error)
	opened io.ReadWriteCloser
}

// Write sends the session's requests, opening it first, at the first.
func (s *lazySession) Write(p []byte) (int, error) {
	if s.opened == nil {
		opened, err := s.open()
		if err != nil {
			return 0, err
		}
		s.opened = opened
	}
	return s.opened.Write(p)
}

// Read reads the session's answers: none before it has opened.
func (s *lazySession) Read(p []byte) (int, error) {
	if s.opened == nil {
		return 0, io.EOF
	}
	return s.opened.Read(p)
}

// Close ends the session, when it opened.
func (s *lazySession) Close() error {
	if s.opened == nil {
		return nil
	}
	return s.opened.Close()
}
