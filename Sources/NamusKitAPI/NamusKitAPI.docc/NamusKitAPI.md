# ``NamusKitAPI``

Talk to HTTP APIs with typed endpoints, retries that never repeat what shouldn't be repeated, fresh credentials on
every attempt, a network route you choose, and a budget that paces writes.

## Overview

An ``APIClient`` sends ``Endpoint`` values to one API. An endpoint says what to send and how to read the answer. The
client builds its request under the base URL, sends it on a ``NetworkRoute`` through the ``Middleware`` you give it,
retries it under a ``RetryPolicy``, and decodes the answer, or throws an ``APIError`` that says what went wrong.

Everything the client depends on comes through its initialiser: the route, the middleware, the clock and the log
sink. There are no shared sessions or singletons, so tests can stub the network and control time.

## Topics

### Essentials

- <doc:GettingStarted>
- ``APIClient``
- ``Endpoint``
- ``APIError``

### Building requests

- ``RequestPath``
- ``HTTPMethod``
- ``RequestBody``

### Retrying and pacing

- ``RetryPolicy``
- ``WriteBudget``

### Credentials and signing

- ``Middleware``
- ``AuthorizationMiddleware``
- ``SigningMiddleware``

### Network routes

- ``NetworkRoute``
- ``DirectRoute``
- ``PrivateRoute``
- ``SwitchableRoute``
