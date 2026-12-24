# ``NamusKitMedia``

Photos, videos and voice notes: prepare them for sending, make thumbnails and placeholders, describe them for the
receiver, and move large files in checked, resumable chunks.

## Overview

The kit has no interface and sends nothing: pickers, players and recorders' buttons belong to the app, and so does
the network. It takes what the app picked or recorded and gives back files and bytes ready to send, and on the other
side checks what arrives before anything is decoded or kept.

- **Photos.** ``PhotoProcessor`` decodes a photo only after its header passes the ``DecodingLimits``, at no more
  pixels than each copy needs, turns it upright, removes its metadata unless ``MetadataPolicy`` says otherwise, and
  writes it as JPEG or HEIC (``ImageEncoding``), within a byte limit if asked, with a thumbnail and a
  ``Placeholder``.
- **Public photos.** A ``PhotoHost`` publishes a ``PreparedPhoto`` where anyone with its address can fetch it, and
  says where in a ``HostedPhoto``. It takes only a photo prepared with ``MetadataPolicy/removeAll``, and refuses any
  other before any work. The seam is a protocol: a host that publishes over a network lives in a wiring kit, and
  ``InMemoryPhotoHost`` stands in for one in tests and previews.
- **Videos.** ``VideoTranscoder`` writes a video again as an MP4 at the size, bit rates and codec of its
  ``VideoSettings``, in standard-range Rec. 709 colour with HDR tone-mapped, and takes poster frames, both within the
  ``DecodingLimits``. ``VideoDetails`` reads a video's length, size and sound.
- **Voice notes.** ``VoiceNoteSettings`` gives a recorder mono AAC settings, and ``VoiceNoteDetails`` reads a
  recording's length and ``Waveform``.
- **Descriptions.** A ``MediaDescriptor`` carries a ``MediaKind``, size, shape, length, ``ContentHash``, a reference
  to the key that opens sealed media, and a placeholder or waveform, in a compact binary form newer writers can extend.
- **Chunks.** ``FileChunker`` makes a file's ``ChunkManifest`` and reads its chunks; ``ChunkAssembler`` writes them
  back in any order, up to a size the app sets, checks each chunk's SHA-256 and the whole file's against the hash the
  app trusts, and resumes after a restart.

Long work, such as a transcode or hashing a large file, is a ``MediaOperation``: its progress is an `AsyncStream`, and
cancelling it leaves no partial file behind. Every error is a ``MediaError``, which writes nothing personal in a log.

Give each of them the app's NamusKitCore `Log` to see what they do: photos write under "media.photos", videos under
"media.videos", and chunks under "media.chunker" and "media.assembler". The values read from a file take one too:
``VideoDetails`` writes under "media.videos", ``VoiceNoteDetails`` under "media.voice-notes", and ``ContentHash``
under "media.hashes". They write sizes, lengths, byte counts and chunk numbers, never a file's name, a hash, a pixel, a
frame or a byte of what's sent. Media that anyone could send and this
kit turns down is a warning; a failure on the device is an error.

## Getting started

Prepare a photo and describe it:

```swift
import NamusKitMedia

let processor = PhotoProcessor(log: log)
let photo = try await processor.prepare(.file(pickedURL), settings: .standard)

let descriptor = try MediaDescriptor(
    kind: .photo,
    byteCount: photo.image.data.count,
    contentHash: ContentHash(of: photo.image.data),
    mimeType: photo.image.format.mimeType,
    pixelSize: photo.image.pixelSize,
    placeholder: photo.placeholder
)
send(descriptor.rawRepresentation)
```

Make a video smaller, showing progress:

```swift
let operation = VideoTranscoder(log: log).transcode(pickedVideo, to: outgoingURL, settings: .compact)
Task { for await fraction in operation.progress { model.progress = fraction } }
let video = try await operation.output
```

Send a large file in chunks, and put it together on the other side:

```swift
let chunker = FileChunker(log: log)
let manifest = try await chunker.manifest(of: outgoingURL).output
for index in manifest.chunkIndices(resumingAt: receiverOffset) {
    try await transport.send(chunker.chunk(index, of: outgoingURL, manifest: manifest))
}

// On the receiving side, with the hash from the descriptor in the end-to-end encrypted message:
let assembler = try await ChunkAssembler(
    manifest: manifest,
    expecting: descriptor.contentHash,
    file: partialURL,
    maximumByteCount: 500 << 20,
    log: log
)
try await assembler.receive(chunk)
try await assembler.finish()
```

## Topics

### Photos

- ``PhotoProcessor``
- ``PhotoSettings``
- ``PreparedPhoto``
- ``ImageSource``
- ``ImageEncoding``
- ``ImageFormat``
- ``EncodedImage``
- ``MetadataPolicy``
- ``DecodingLimits``
- ``PixelSize``
- ``Placeholder``

### Public photos

- ``PhotoHost``
- ``HostedPhoto``
- ``InMemoryPhotoHost``

### Videos

- ``VideoTranscoder``
- ``VideoSettings``
- ``VideoCodec``
- ``VideoDetails``

### Voice notes

- ``VoiceNoteSettings``
- ``VoiceNoteDetails``
- ``Waveform``

### Describing media

- ``MediaDescriptor``
- ``MediaKind``
- ``ContentHash``

### Sending in chunks

- ``FileChunker``
- ``ChunkManifest``
- ``Chunk``
- ``ChunkAssembler``

### Work and errors

- ``MediaOperation``
- ``MediaError``
