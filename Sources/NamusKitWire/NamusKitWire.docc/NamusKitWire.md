# ``NamusKitWire``

Byte formats for apps: binary fields, framing, TLV records, versioned payloads, canonical JSON, hex and base64url.

## Overview

Every decoder here reports bad input by throwing and never traps, so bytes from the network can be passed straight
in. The kit's own decoders throw a ``WireError``; decoding a ``JSONValue`` through a `Decoder` can also throw that
decoder's errors.

The kit is pure value code, so it doesn't log: the code that calls it logs what it does with the bytes, and a
``WireError`` it catches, which a log writes as its type and case alone, never the bytes.

Binary fields, varints, frames, TLV records, versioned payloads and base64url give each value one spelling, and
decoding refuses any other, such as a varint with redundant bytes or base64url with stray bits. Their bytes can be
compared, hashed and signed as they are. Hex decodes either letter case, so compare the bytes it decodes to rather
than the text. JSON has many spellings of one value, so compare, hash and sign the bytes ``CanonicalJSONEncoder``
writes for it: never the bytes received, nor ``JSONValue`` equality, which counts strings that differ only in
Unicode normalization as equal.

### Getting started

Write and read a binary message field by field:

```swift
var writer = ByteWriter()
writer.write(UInt8(1))                          // version
writer.write(UInt64(timestamp))                 // big-endian unless you say otherwise
try writer.write(name, lengthPrefix: .uint8)    // throws rather than truncating
writer.writeLEB128(UInt64(count))

var reader = ByteReader(writer.data)
let version = try reader.read(UInt8.self)
let sentAt = try reader.read(UInt64.self)
let sender = try reader.readString(lengthPrefix: .uint8)
let items = try reader.readLEB128(UInt64.self)
try reader.expectEnd()
```

Send messages over a stream, and take them back out of chunks of any size:

```swift
let format = FrameFormat(maximumPayloadLength: 1 << 20)     // a 4-byte big-endian length, then the payload
try connection.send(format.encode(message))

var decoder = FrameDecoder(format: format)
for frame in try decoder.decode(chunk) { handle(frame) }
```

Version a payload so older readers report newer data instead of misreading it:

```swift
enum NoteVersion: UInt8 { case first = 1, second = 2 }
let envelope = EnvelopeFormat<NoteVersion>()
switch try envelope.decode(bytes) {
case .known(.first, let payload): readFirst(payload)
case .known(.second, let payload): readSecond(payload)
case .unknown(let version, _): askForUpdate(version)
}
```

Sign JSON by its canonical bytes (RFC 8785):

```swift
let bytes = try CanonicalJSONEncoder().encode(request)
```

Check JSON you received by parsing it strictly, which refuses repeated keys and anything else readers could see
differently, then canonicalizing what you parsed. From then on use the parsed value, never the received bytes:

```swift
let value = try JSONValue(parsing: received)
guard key.isValidSignature(signature, for: try CanonicalJSONEncoder().encode(value)) else { throw … }
```

## Topics

### Binary fields

- ``ByteWriter``
- ``ByteReader``
- ``ExactWidthInteger``
- ``Endianness``
- ``IntegerEncoding``

### Streams and records

- ``FrameFormat``
- ``FrameDecoder``
- ``TLVFormat``
- ``TLVRecord``

### Versioned payloads

- ``EnvelopeFormat``
- ``VersionedEnvelope``

### JSON

- ``JSONValue``
- ``CanonicalJSONEncoder``

### Text encodings

- ``Hex``
- ``Base64URL``

### Errors

- ``WireError``
