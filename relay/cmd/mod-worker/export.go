package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"math"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// exportConfig is where the worker serves the data-rights exports people ask for (SR12), at rights.ExportPath: on a
// loopback address, which only the operator's proxy or tunnel reaches from outside, and at what pace each network may
// ask.
type exportConfig struct {
	// Listen is the loopback address and port the route listens on, such as "[::1]:7790": never another address, so
	// nothing reaches it but through the operator's proxy.
	Listen string `json:"listen"`
	// Origin is the https origin people reach the route at, such as "https://relay.example.org", with no path: a
	// request's credential is checked against its URL there, never against the Host header the request gives, and an
	// export's link is made under it.
	Origin string `json:"origin"`
	// ClientHeader is the header the operator's proxy gives each request's client address in, one address alone, such
	// as "X-Real-IP"; empty takes the connection's own address, for a route only the host's own programs reach.
	ClientHeader string `json:"clientHeader"`
	// Burst is how many requests a network may make at once: an IPv6 /64, or an IPv4 address. Zero means
	// defaultExportBurst.
	Burst int `json:"burst"`
	// Every is how long a network waits for each request past its burst. Zero means defaultExportEvery.
	Every config.Duration `json:"every"`
}

// The pace the export route keeps each network to when its configuration doesn't say: each request rights takes
// writes for good, a case or a read the sealed store keeps, so a network makes few.
const (
	defaultExportBurst = 3
	defaultExportEvery = 10 * time.Minute
)

// exportBodyLimit is the most bytes the export route reads of a request's body: its requests are GETs, which carry
// none, so a credential's payload is all a body could be checked for.
const exportBodyLimit = 1 << 10

// exportWork is the longest the route works on one request, so a slow store or scan never holds it open.
const exportWork = 45 * time.Second

// What an export route's configuration is refused with.
const (
	notLoopback strict.Problem = "not a loopback address and port: the route is reached only through the operator's proxy"
	badOrigin   strict.Problem = "not an https origin: a scheme, a host, and no path, user, query or fragment"
	badPace     strict.Problem = "a pace below zero"
)

// check refuses, into refusals at path, a route that listens anywhere but on a loopback address and port, an origin
// that isn't an https origin, and a pace below zero.
func (c exportConfig) check(path string, refusals *strict.Collector) {
	if listen, err := netip.ParseAddrPort(c.Listen); err != nil || !listen.Addr().IsLoopback() || listen.Port() == 0 {
		refusals.Refuse(path+".listen", notLoopback)
	}
	if link, err := url.Parse(c.Origin); err != nil || link.Scheme != "https" || link.Host == "" || link.User != nil ||
		link.Path != "" || link.RawQuery != "" || link.Fragment != "" || link.Opaque != "" {
		refusals.Refuse(path+".origin", badOrigin)
	}
	if c.Burst < 0 {
		refusals.Refuse(path+".burst", badPace)
	}
	if c.Every < 0 {
		refusals.Refuse(path+".every", badPace)
	}
}

// exporter makes and serves data-rights exports: package rights' Rights.
type exporter interface {
	// Export makes an export for the request the credential in header says a key made, and returns its link.
	Export(ctx context.Context, header string, request httpauth.Request) (rights.Link, error)
	// Download returns the export the path of a link names.
	Download(ctx context.Context, path string) ([]byte, error)
}

// exportHandler serves the export route: a GET of rights.ExportPath asks for an export, and a GET of a link below it
// downloads one, each within its network's pace.
type exportHandler struct {
	exports exporter
	origin  string
	header  string // the header the client's address is in; empty for the connection's own
	limits  *ratelimit.Table
	keyer   ratelimit.Keyer
	tally   tally
}

// exportClass is the class of the route's rate limit.
const exportClass ratelimit.Class = "export"

// newExportHandler makes the route over exports, as c configures it, timing each network's pace on now; random gives
// the salt of the keyed hashes the pace keeps networks under, so no address is held in clear.
func newExportHandler(exports exporter, c exportConfig, now func() time.Time, random io.Reader,
	counts tally) (*exportHandler, error) {
	burst, every := c.Burst, time.Duration(c.Every)
	if burst == 0 {
		burst = defaultExportBurst
	}
	if every == 0 {
		every = defaultExportEvery
	}
	limits, err := ratelimit.NewTable(ratelimit.Config{Limits: []ratelimit.Limit{{Class: exportClass,
		Scope: ratelimit.ScopeNetwork64, Burst: burst, PerSecond: 1 / every.Seconds()}}}, now)
	if err != nil {
		return nil, err
	}
	keyer, err := ratelimit.NewKeyer(random)
	if err != nil {
		return nil, err
	}
	return &exportHandler{exports: exports, origin: c.Origin, header: c.ClientHeader, limits: limits, keyer: keyer,
		tally: counts}, nil
}

// ServeHTTP answers one request. No answer says more than its status: an error's text never reaches the client.
func (h *exportHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	isRoute, isLink := r.URL.Path == rights.ExportPath, strings.HasPrefix(r.URL.Path, rights.ExportPath+"/")
	switch {
	case !isRoute && !isLink:
		h.refuse(w, http.StatusNotFound)
		return
	case r.Method != http.MethodGet:
		w.Header().Set("Allow", http.MethodGet)
		h.refuse(w, http.StatusMethodNotAllowed)
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, exportBodyLimit))
	if err != nil {
		h.refuse(w, http.StatusRequestEntityTooLarge)
		return
	}
	client, found := h.client(r)
	if !found {
		h.refuse(w, http.StatusBadRequest)
		return
	}
	home, _ := ratelimit.Networks(client)
	if wait, ok := h.limits.Take(1, h.keyer.Key(exportClass, ratelimit.ScopeNetwork64, home.String())); !ok {
		w.Header().Set("Retry-After", strconv.FormatInt(int64(math.Ceil(min(wait, 24*time.Hour).Seconds())), 10))
		h.tally.Add("exports.limited", 1)
		h.refuse(w, http.StatusTooManyRequests)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), exportWork)
	defer cancel()
	if isLink {
		document, err := h.exports.Download(ctx, r.URL.Path)
		if err != nil {
			h.refuse(w, statusOf(err))
			return
		}
		h.tally.Add("exports.downloaded", 1)
		h.answer(w, document)
		return
	}
	link, err := h.exports.Export(ctx, r.Header.Get("Authorization"), httpauth.Request{Method: r.Method,
		URL: h.origin + r.URL.RequestURI(), Body: body})
	if err != nil {
		h.refuse(w, statusOf(err))
		return
	}
	answer, err := json.Marshal(struct {
		V       int    `json:"v"`
		Link    string `json:"link"`
		Expires int64  `json:"expires"`
	}{V: 1, Link: h.origin + link.Path(), Expires: link.Expires.Unix()})
	if err != nil {
		h.refuse(w, http.StatusInternalServerError)
		return
	}
	h.tally.Add("exports.made", 1)
	h.answer(w, answer)
}

// client is the address r came from: the one the proxy's header gives, which must be one address alone, or the
// connection's own when no header is configured.
func (h *exportHandler) client(r *http.Request) (netip.Addr, bool) {
	text := r.RemoteAddr
	if h.header == "" {
		port, err := netip.ParseAddrPort(text)
		return port.Addr(), err == nil
	}
	values := r.Header.Values(h.header)
	if len(values) != 1 {
		return netip.Addr{}, false
	}
	addr, err := netip.ParseAddr(strings.TrimSpace(values[0]))
	return addr, err == nil
}

// answer writes document, JSON, as the answer.
func (h *exportHandler) answer(w http.ResponseWriter, document []byte) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(document)
}

// refuse answers with status alone, and counts a refusal that isn't the client's.
func (h *exportHandler) refuse(w http.ResponseWriter, status int) {
	if status >= http.StatusInternalServerError {
		h.tally.Add("exports.failed", 1)
	}
	http.Error(w, http.StatusText(status), status)
}

// statusOf is the status that answers err, from rights' Export or Download: 401 for a credential that doesn't pass,
// 404 for no export or one kept damaged, which the key's next request replaces, 410 for one whose link expired, and
// 503 for a store that failed, as the request is to be made again.
func statusOf(err error) int {
	switch {
	case errors.Is(err, rights.ErrCredential):
		return http.StatusUnauthorized
	case errors.Is(err, rights.ErrNoExport), errors.Is(err, rights.ErrDamaged):
		return http.StatusNotFound
	case errors.Is(err, rights.ErrExpired):
		return http.StatusGone
	}
	return http.StatusServiceUnavailable
}

// exportLimits are the export server's bounds on a client (package httpserver): ten seconds to send a request's
// header and thirty for the whole request, the time the route works on a request and fifteen seconds more to take its
// answer, two minutes for an idle connection, and 16 KiB of header.
func exportLimits() httpserver.Limits {
	return httpserver.Limits{ReadHeader: config.Duration(10 * time.Second), Read: config.Duration(30 * time.Second),
		Write: config.Duration(exportWork + 15*time.Second), Idle: config.Duration(2 * time.Minute),
		HeaderBytes: 16 << 10}
}

// serveExports serves the export route, handler, on listener, within its bounds, reading no request's body past
// exportBodyLimit, until ctx ends; then it lets the requests it's answering finish, for up to shutdownWait, and returns
// nil, or the listener's failure before. The server's own errors, such as a client's broken request, are counted as
// exports.broken, never written, as they may name the client.
func serveExports(ctx context.Context, listener net.Listener, handler http.Handler, counts tally) error {
	return httpserver.Serve(ctx, listener, handler, httpserver.Options{Limits: exportLimits(),
		BodyBytes: exportBodyLimit, ShutdownWait: shutdownWait, Errors: func() { counts.Add("exports.broken", 1) }})
}
