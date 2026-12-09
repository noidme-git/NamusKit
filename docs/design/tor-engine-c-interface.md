# Draft: a C interface for Tor engines

Status: **proposal, not agreed.** Nothing in NamusKitTor depends on it, and its documentation doesn't promise it. It
belongs to whichever separate product first wraps a Tor library (for example Arti) as a `TorEngine`, and moves into
that product's own documentation once agreed.

## Why

A Tor library written in another language is easiest to wrap when it exposes a few plain C functions. If engines
share one shape, the Swift wrapper is the same few lines for each: one call per `TorEngine` requirement.

## Proposed functions

Every function takes an opaque handle, so the library keeps no process-wide state and two engines (for example in
tests) can run side by side. All of them return at once except `tor_engine_stop`, and may be called from any thread.

```c
typedef struct tor_engine tor_engine;

// Makes an engine with its state and cache under `data_directory`. Returns NULL when it can't.
tor_engine *tor_engine_create(const char *data_directory);
// Starts Tor with its SOCKS5 proxy on a loopback address at `socks_port` (0: a free port of the library's choice).
// Returns 0, or a negative code when it can't start.
int32_t tor_engine_start(tor_engine *engine, uint16_t socks_port);
// 1 while Tor runs, bootstrapping or ready; 0 once its run has ended, on its own or stopped.
int32_t tor_engine_is_running(const tor_engine *engine);
// The bootstrap's progress, from 0 to 100. 100 means Tor can build circuits.
int32_t tor_engine_bootstrap_percent(const tor_engine *engine);
// Writes the proxy's numeric host (such as "127.0.0.1" or "::1") into `host` and returns its port, or returns 0
// while the proxy doesn't accept connections.
uint16_t tor_engine_socks_address(const tor_engine *engine, char *host, size_t host_capacity);
// Stops Tor, a bootstrap under way included, and returns once its run has ended. Returns 0.
int32_t tor_engine_stop(tor_engine *engine);
// Frees the engine; stops it first if it runs.
void tor_engine_destroy(tor_engine *engine);
```

The library keeps no text status: a bootstrap's description can name relays and addresses, which a log mustn't
carry, so progress is a number alone.

## Open questions

- Whether the data directory belongs at creation or at each start.
- Whether the library should offer a status callback instead of being polled.
