# Third-party notices

NamusKit's own code is under the MIT licence in [LICENSE](LICENSE). The repository also holds data that others
published, which tests and tools read and no kit ships. Each is listed here with the notice its licence asks for, and
the file that holds it points here. After them come the packages NamusKit fetches to build or check itself.

## Data held in the repository

### NIP-44 version 2 test vectors

[`Tests/NamusKitNostrTests/Molecules/NIP44Vectors.swift`](Tests/NamusKitNostrTests/Molecules/NIP44Vectors.swift) holds
the vectors of `nip44.vectors.json`, from [github.com/paulmillr/nip44](https://github.com/paulmillr/nip44), the file
whose SHA-256 the NIP-44 specification publishes for implementations to test against.
[`relay/seal/testdata/nip44.vectors.json`](relay/seal/testdata/nip44.vectors.json), which only the relay parts' tests
read, is that file, unchanged. Neither that repository nor the specification's states a licence for the file.

### The Unicode Character Database

[`Tools/namus/Sources/NamusSyntax/Atoms/UnicodeTables.swift`](Tools/namus/Sources/NamusSyntax/Atoms/UnicodeTables.swift),
which only the language's own tools build, holds the data Normalization Form C needs, written by
`Tools/namus/Scripts/unicode-tables.py` from the Unicode Character Database 16.0.0, under the Unicode License v3.
[`relay/intake/internal/grapheme/tables.go`](relay/intake/internal/grapheme/tables.go) holds the properties that split
text into grapheme clusters, written by its test, `ucd_test.go`, from the same database and version, under the same
licence. [`relay/fold/tables.go`](relay/fold/tables.go) holds the character properties and case foldings the relay
parts' fold reads, written by `relay/fold/gen/tables.py` from the Unicode Character Database 17.0.0, and
[`relay/fold/digits.go`](relay/fold/digits.go) the numeric values of digits, written by `relay/fold/gen/digits.py`
from the same version, under the same licence. A server built from `relay/fold` or `relay/intake` includes their
tables, so whoever ships one carries this notice:

```text
UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2026 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.
```

### BIP-340 test vectors

[`relay/nostr/testdata/bip340-test-vectors.csv`](relay/nostr/testdata/bip340-test-vectors.csv), which only the relay
parts' tests read, is BIP-340's `test-vectors.csv`, unchanged, from
[github.com/bitcoin/bips](https://github.com/bitcoin/bips/tree/master/bip-0340). BIP-340, by Pieter Wuille, Jonas Nick
and Tim Ruffing, is under the 2-clause BSD licence:

```text
Copyright (c) Pieter Wuille, Jonas Nick and Tim Ruffing, the authors of BIP-340

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### Signature Version 4 signing examples

[`relay/backup/sigv4_test.go`](relay/backup/sigv4_test.go), which only the relay parts' tests read, holds two of the
signing examples in Amazon Simple Storage Service's API Reference, "Examples: Signature Calculations"
([docs.aws.amazon.com](https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html)): the GET Object
and PUT Object requests, their headers and the signature the reference gives for each. The access key ID and secret in
them are the documentation's placeholders, and no one's.

### Go's ChaCha8 test vector

[`relay/testkit/testkit_test.go`](relay/testkit/testkit_test.go), which only the relay parts' tests build, holds a
seed and the first two outputs of the ChaCha8 test vector in Go's `src/internal/chacha8rand/rand_test.go`
([github.com/golang/go](https://github.com/golang/go/blob/go1.26.3/src/internal/chacha8rand/rand_test.go), as of Go
1.26.3), to check that `testkit.Random` reads math/rand/v2's ChaCha8. Go, by the Go Authors, is under the 3-clause BSD
licence:

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Packages fetched to build or check NamusKit

They aren't held in the repository, and each comes with its own notices.

- [swift-secp256k1](https://github.com/21-DOT-DEV/swift-secp256k1), under the MIT licence, which NamusKitNostr links
  for BIP-340 Schnorr signatures and ECDH. It includes Bitcoin Core's libsecp256k1, also under the MIT licence, and
  parts of Apple's swift-crypto, under the Apache License 2.0 with its NOTICE file. An app that links NamusKitNostr
  ships all three, so it carries their notices, which come with the package's source.
- [nostr-tools](https://github.com/nbd-wtf/nostr-tools), released into the public domain under the Unlicense, which
  only the conformance check in `Tools/nostr-conformance` installs, with the packages its README lists.
  `Tests/NamusKitNostrTests/Molecules/NIP44ExtendedLengthVectors.swift` holds payloads it sealed, and
  `relay/seal/nip44_test.go` the same payloads' checksums; [`relay/seal/nip19_test.go`](relay/seal/nip19_test.go)
  holds pointers it encoded, beside NIP-19's own examples, from
  [nostr-protocol/nips](https://github.com/nostr-protocol/nips).
- [strfry](https://github.com/hoytech/strfry) 1.1.3, under the GNU General Public License, version 3, which only the
  relay parts' harness builds, in Docker, from the source
  [`relay/harness/Dockerfile.strfry`](relay/harness/Dockerfile.strfry) pins, with the Ubuntu packages it names.
  Nothing here holds or publishes strfry or that image, and no relay part includes its code.

### Go modules of the relay parts

[`relay/go.mod`](relay/go.mod) requires these modules at these versions, and [`relay/go.sum`](relay/go.sum) pins
their hashes. Each is given to one package of the relay parts, by the maintainers' decision that the allowlist in
[`relay/layout/deps_test.go`](relay/layout/deps_test.go) names. A server built from that package includes the
module's code, so whoever ships one carries its notices, which come with the module's source.

- [golang.org/x/text](https://pkg.go.dev/golang.org/x/text) v0.45.0, under the 3-clause BSD licence (the Go
  Authors): its `unicode/norm` package, given to `relay/fold` for Normalization Form KC.
- [github.com/decred/dcrd/dcrec/secp256k1/v4](https://pkg.go.dev/github.com/decred/dcrd/dcrec/secp256k1/v4)
  v4.4.1, under the ISC licence (the btcsuite, Decred and Lightning Network developers): its root package, the
  secp256k1 curve, given to `relay/seal` for keys that sign and open messages.
