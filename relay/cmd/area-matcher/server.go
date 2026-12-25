package main

import (
	"context"
	"errors"
	"log"
	"net"
	"net/http"
	"time"
)

// shutdownWait is how long the matcher lets the requests it's answering finish once it's told to stop.
const shutdownWait = 30 * time.Second

// newHTTPServer makes the server that answers with handler, within limits. Its own error log, whose lines name a
// client's address, writes nothing: each line only counts, through counted.
func newHTTPServer(handler http.Handler, limits serverLimits, counted func()) *http.Server {
	return &http.Server{
		Handler:                      handler,
		ReadHeaderTimeout:            time.Duration(limits.ReadHeader),
		ReadTimeout:                  time.Duration(limits.Read),
		WriteTimeout:                 time.Duration(limits.Write),
		IdleTimeout:                  time.Duration(limits.Idle),
		MaxHeaderBytes:               int(limits.HeaderBytes),
		DisableGeneralOptionsHandler: true,
		ErrorLog:                     log.New(countedLines(counted), "", 0),
	}
}

// countedLines is a log's writer that counts each line it's given, and writes none of it.
type countedLines func()

// Write counts a line, and drops it.
func (count countedLines) Write(line []byte) (int, error) {
	count()
	return len(line), nil
}

// serve answers with handler on listener, within limits, until ctx ends; then it lets the requests it's answering
// finish, for up to shutdownWait, and returns. It returns the server's error when it fails before.
func serve(ctx context.Context, listener net.Listener, handler http.Handler, limits serverLimits,
	counted func()) error {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	server := newHTTPServer(handler, limits, counted)
	shutDown := make(chan struct{})
	go func() {
		defer close(shutDown)
		<-ctx.Done()
		stopping, stopped := context.WithTimeout(context.Background(), shutdownWait)
		defer stopped()
		_ = server.Shutdown(stopping)
	}()
	err := server.Serve(listener)
	cancel()
	<-shutDown
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}
