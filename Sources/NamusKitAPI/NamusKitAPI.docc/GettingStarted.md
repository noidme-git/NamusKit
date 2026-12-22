# Getting started

Make a client for your API, describe each call as an endpoint, and send it.

## Make a client

A client talks to one API. Give it the base URL that every path goes under:

```swift
import NamusKitAPI

let client = APIClient(baseURL: URL(string: "https://api.example.com/v1/")!)
```

By default, requests go on a ``DirectRoute`` of the client's own: an ephemeral session that keeps no cookies, cache or
credentials. Failed requests are retried under ``RetryPolicy/standard``, and an attempt that takes more than a minute
fails with ``APIError/timedOut``.

To see what happens to requests, give the client a `Log` from NamusKitCore. The client writes under the category
`api`: methods, statuses, attempts and timings, never paths, queries, headers or bodies. A request that succeeds is
info, a retry a warning, and a request that fails or can't be made an error. Give the same log to the write budget,
the middleware and a switchable route, and they write under `api.write-budget`, `api.authorization`, `api.signing`
and `api.route`; the redirects the client follows go under `api.redirects`. None of them writes a credential.

```swift
let client = APIClient(baseURL: URL(string: "https://api.example.com/v1/")!, log: log)
```

## Describe each call as an endpoint

An ``Endpoint`` is a value: the method, the path, the query, the headers, the body, and the type of the answer. Make
one with a static function for each call of your API:

```swift
struct Profile: Codable, Sendable {
    var id: String
    var name: String
}

extension Endpoint where Response == Profile {
    static func profile(id: String) -> Endpoint {
        Endpoint(path: "profiles/\(id)")
    }

    static func updateProfile(_ profile: Profile) -> Endpoint {
        Endpoint(method: .put, path: "profiles/\(profile.id)", body: .json(profile))
    }
}

extension Endpoint where Response == Void {
    static func deleteProfile(id: String) -> Endpoint {
        Endpoint(method: .delete, path: "profiles/\(id)")
    }
}
```

A path is a ``RequestPath``: its literal text gives the structure, and each value you interpolate stays inside its
segment. A name such as `"report/2026.pdf"` goes as `report%2F2026.pdf`, one segment, never two, and a `;` or `+` in a
value is escaped too. When a value really is a path of several segments, such as a file inside a folder, say so with
`subpath:`:

```swift
Endpoint(path: "files/\(name)")                     // one segment, whatever the name holds
Endpoint(path: "folders/\(folder)/\(subpath: file)") // the file's own slashes separate segments
```

A path can't climb out of the base URL: a `.` or `..` segment, or an empty value, fails with ``APIError/invalidURL``
before anything is sent. Query values are plain text too, and the client percent-encodes them.

A `Decodable` answer is read as JSON, a `Void` one is ignored, and a `Data` one comes back as it was sent. For any other
format, pass a `decode` closure, which also sees the answer's headers.

## Send it, and handle what went wrong

```swift
do throws(APIError) {
    let profile = try await client.send(.profile(id: "42"))
    show(profile)
} catch .unacceptableStatus(let response, _) where response.statusCode == 404 {
    showMissing()
} catch .cancelled {
    // The task was cancelled: nothing to show.
} catch {
    showFailure(error)
}
```

``APIClient/send(_:priority:)`` throws only ``APIError``, so a `catch` can match its cases directly. The cases that
come before the server acts on a request, such as ``APIError/routeUnavailable``, are safe to try again later. An error
describes itself only by its case and a status or error code, such as `APIError.unacceptableStatus 404`, so logging
one writes nothing from the request.

## Retry safely

A request is retried when its failure is likely to pass, with waits that grow and are partly random. A request that
isn't idempotent, such as a `POST`, is retried only when the server can't have acted on it, so it never happens
twice. If your server deduplicates a `POST`, say so:

```swift
var endpoint = Endpoint<Receipt>(method: .post, path: "payments", headers: ["Idempotency-Key": key], body: .json(payment))
endpoint.isIdempotent = true
```

## Add credentials

Middleware runs for every attempt, so credentials and signatures are fresh on retries too. When the server answers
401, the request is sent once more with a newer credential, and requests refused together share one renewal:

```swift
let client = APIClient(
    baseURL: URL(string: "https://api.example.com/v1/")!,
    middleware: [
        AuthorizationMiddleware.bearer {
            try await tokens.accessToken()
        } renew: {
            try await tokens.refreshedAccessToken()
        },
        SigningMiddleware { request in
            try signer.headers(for: request)
        },
    ]
)
```

When the server redirects a request to another origin, only the header fields that describe the content asked for,
such as `Accept` and `Content-Type`, go with it. Credentials, signatures, keys and every other field stay behind, and a
redirect from `https` to `http` isn't followed. Keep credentials in middleware rather than in a session's
`httpAdditionalHeaders`, which the session sends with every request.

## Hide the device's address

A ``PrivateRoute``, such as one through Tor, hides the device's network address from the server. A ``SwitchableRoute``
follows a setting, and while the setting is on, requests go privately or not at all:

```swift
let route = SwitchableRoute(direct: DirectRoute(), private: privateRoute) {
    await settings.hidesNetworkAddress
}
let client = APIClient(baseURL: baseURL, route: route)

// After the person changes the setting:
await route.apply()
```

Every request reads the setting as it's sent. A socket reads it once, as it opens, so call
``SwitchableRoute/apply()`` after every change of the setting: when a socket may be open on the route the setting
left, it signals a change on ``NetworkRoute/changes()``, and the sockets that follow the route close and open again
on the other one.

## Pace writes

When a server limits how fast a client may write, give the client a ``WriteBudget``. Endpoints that are writes wait
for it, the most urgent first, and a 429 answer empties it for as long as the server asks. An endpoint starts as a
write when its method isn't safe; set ``Endpoint/isWrite`` to `false` for a `POST` that only reads, such as a search:

```swift
let budget = WriteBudget(burst: 30, refillPerSecond: 1.5, reserves: [.low: 10])
let client = APIClient(baseURL: baseURL, writeBudget: budget)
try await client.send(.postMessage(text), priority: .high)
```

## Test without a network

Give the client a ``DirectRoute`` whose session answers from a `URLProtocol` subclass of your own, and a clock you
control, so retries and timeouts take no real time:

```swift
let route = DirectRoute { configuration in
    configuration.protocolClasses = [StubURLProtocol.self]
}
let client = APIClient(baseURL: baseURL, route: route, clock: testClock)
```
