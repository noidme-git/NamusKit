package main

import (
	"net/http"
	"net/netip"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The methods each route takes, as Allow gives them.
const (
	blobMethods   = "GET, HEAD, DELETE, OPTIONS"
	uploadMethods = "HEAD, PUT, OPTIONS"
	listMethods   = "GET, OPTIONS"
	reportMethods = "PUT, OPTIONS"
)

// handler answers every namespace's requests. The request's host alone picks the namespace, as the connection gave
// it: never a header a client or a proxy sets, such as X-Forwarded-Host, so no request reaches another namespace's
// blobs. Every answer lets any web page read it (BUD-01's CORS).
//
// Bound: fixed, the server's own words, which the code gives.
type handler struct {
	sites blob.Namespaces[*site]
	proxy proxy
	words refusalWords // the server's own, for a host no namespace answers on
}

// newHandler makes the handler of sites, which reads clients' addresses as p says.
func newHandler(sites blob.Namespaces[*site], p proxy) *handler {
	return &handler{sites: sites, proxy: p, words: serverWords()}
}

// ServeHTTP answers r at the namespace its host names, by its path: a blob's address, /upload, /list/<pubkey>, or
// /report where the namespace takes reports.
func (h *handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	header := w.Header()
	header.Set("Access-Control-Allow-Origin", "*")
	header.Set("Access-Control-Expose-Headers", "*")
	space, err := h.sites.Pick(r.Host)
	if err != nil {
		refuse(w, refusalIn(h.words, err))
		return
	}
	s := space.Profile
	path := r.URL.Path
	switch key, isList := strings.CutPrefix(path, "/list/"); {
	case path == "/upload":
		s.answer(w, r, uploadMethods, func() {
			if r.Method == http.MethodPut {
				s.upload(w, r, h.proxy.clientOf(r))
			} else {
				s.preflight(w, r)
			}
		})
	case path == "/report" && s.reports != nil:
		s.answer(w, r, reportMethods, func() { s.report(w, r, h.proxy.clientOf(r)) })
	case isList:
		s.answer(w, r, listMethods, func() { s.list(w, r, key) })
	default:
		hash, isBlob := blobAddress(path)
		if !isBlob {
			s.refuse(w, noSuchBlob())
			return
		}
		s.answer(w, r, blobMethods, func() {
			if r.Method == http.MethodDelete {
				s.remove(w, r, hash)
			} else {
				s.serveBlob(w, r, hash)
			}
		})
	}
}

// answer answers r at a route that takes methods: OPTIONS with them, as BUD-01 asks of every route, a method the
// route doesn't take with 405 and them, and any other with serve.
func (s *site) answer(w http.ResponseWriter, r *http.Request, methods string, serve func()) {
	header := w.Header()
	switch {
	case r.Method == http.MethodOptions:
		header.Set("Allow", methods)
		header.Set("Access-Control-Allow-Methods", methods)
		header.Set("Access-Control-Allow-Headers", "Authorization, *")
		header.Set("Access-Control-Max-Age", "86400")
		w.WriteHeader(http.StatusNoContent)
	case !slices.Contains(strings.Split(methods, ", "), r.Method):
		header.Set("Allow", methods)
		s.refuse(w, refused(http.StatusMethodNotAllowed, nostr.CodeInvalid, "this route doesn't take the method"))
	default:
		serve()
	}
}

// blobAddress reads path as a blob's address (BUD-01): "/", its hash as 64 lowercase hex digits, and an extension
// or none. It returns the hash, or false for any other path, one with the hash in capitals among them.
func blobAddress(path string) (string, bool) {
	name, found := strings.CutPrefix(path, "/")
	if !found || strings.Contains(name, "/") {
		return "", false
	}
	text, extension, dotted := strings.Cut(name, ".")
	if dotted && extension == "" {
		return "", false
	}
	digest, err := blob.ParseDigest(text)
	if err != nil {
		return "", false
	}
	return digest.String(), true
}

// proxy names the proxies the server trusts to say who their clients are: connections from its networks give their
// client's address in its header. A server no proxy stands in front of trusts none.
type proxy struct {
	from   []netip.Prefix
	header string
}

// clientOf is the address r comes from, which the quota and the report paces count it by: its connection's, or, on a
// trusted proxy's connection, the address the proxy's header gives; the zero Addr when the proxy gives none.
func (p proxy) clientOf(r *http.Request) netip.Addr {
	at, err := netip.ParseAddrPort(r.RemoteAddr)
	if err != nil {
		return netip.Addr{}
	}
	connection := at.Addr().Unmap()
	trusted := p.header != "" && slices.ContainsFunc(p.from, func(network netip.Prefix) bool {
		return network.Contains(connection)
	})
	if !trusted {
		return connection
	}
	client, err := netip.ParseAddr(strings.TrimSpace(r.Header.Get(p.header)))
	if err != nil {
		return netip.Addr{}
	}
	return client.Unmap()
}
