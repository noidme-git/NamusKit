import Foundation
import NamusKitCore
import Testing
@testable import NamusKitMedia

/// Every operation in this kit that reads or writes a file, prepares a photo or a video, makes a decision about what
/// it was sent, or fails writes to the log it's given: at the level docs/KITS.md sets, under its type's category, and
/// with sizes, lengths, byte counts and chunk numbers only, never a file's name or path or what the media holds.
///
/// The tests name every file "zebra-…" in a directory whose name holds an identifier, and check that no message shows
/// that word, a path, or a run of hex digits as long as part of an identifier. They drive ``PhotoProcessor``,
/// ``VideoTranscoder``, ``FileChunker`` and ``ChunkAssembler``, and the values read from a file (``VideoDetails``,
/// ``VoiceNoteDetails`` and ``ContentHash``), so they sit with the organisms, the highest level. A video whose sound
/// the encoder won't write again, which the transcoder notes as it writes the video silent, isn't driven: no generated
/// video makes the system's encoder refuse its sound.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let directory: TemporaryDirectory

    init() throws {
        directory = try TemporaryDirectory()
    }

    /// The log every part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }
}

// MARK: - Photos

extension LogCoverageTests {
    @Test func aProcessorLogsEachPhotoAndWhatItTurnsDown() async throws {
        let processor = PhotoProcessor(log: log)
        let photo = try directory.write(Fixtures.encoded(width: 1200, height: 800), to: "zebra-photo.jpg")
        let notAPhoto = ImageSource.data(Data("zebra".utf8))
        let fitted = PhotoSettings(maximumDimension: 600)
        let tooSmall = PhotoSettings(maximumDimension: 600, maximumByteCount: 100)

        _ = try await processor.prepare(.file(photo), settings: fitted)
        await #expect(throws: MediaError.exceedsByteLimit) {
            try await processor.prepare(.file(photo), settings: tooSmall)
        }
        await #expect(throws: MediaError.unreadable) { try await processor.prepare(notAPhoto) }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try? await processor.prepare(.file(photo))
        }
        await cancelled.value
        _ = try await processor.thumbnail(of: .file(photo), maximumDimension: 100)
        await #expect(throws: MediaError.unreadable) { try await processor.thumbnail(of: notAPhoto) }
        _ = try await processor.placeholder(of: .file(photo))
        await #expect(throws: MediaError.unreadable) { try await processor.placeholder(of: notAPhoto) }
        _ = try processor.pixelSize(of: .file(photo))
        let limited = PhotoProcessor(limits: DecodingLimits(maximumDimension: 100, maximumPixelCount: 10_000), log: log)
        #expect(throws: MediaError.exceedsDecodingLimits) { try limited.pixelSize(of: .file(photo)) }

        let category = "media.photos"
        expectEntry(.info, category, "Preparing a photo from a file as JPEG, at most 600 pixels")
        expectEntry(.debug, category, "Read a photo of 1200×800")
        expectEntry(.debug, category, "Encoded the photo at 80% quality")
        expectEntry(.info, category, "Prepared a photo of 600×400")
        expectEntry(.debug, category, "is over 100: lowering the quality to 70%")
        expectEntry(.debug, category, "is over 100: shrinking to 450 pixels")
        expectEntry(.debug, category, "Still over 100 bytes at the smallest size: giving up")
        expectEntry(.warning, category, "Couldn't prepare a photo: MediaError.exceedsByteLimit")
        expectEntry(.info, category, "Preparing a photo from memory as JPEG, at most 2048 pixels")
        expectEntry(.warning, category, "Couldn't prepare a photo: MediaError.unreadable")
        expectEntry(.info, category, "Couldn't prepare a photo: MediaError.cancelled")
        expectEntry(.debug, category, "Made a thumbnail of 100×")
        expectEntry(.warning, category, "Couldn't make a thumbnail: MediaError.unreadable")
        expectEntry(.debug, category, "Made a placeholder for a photo of 1200×800")
        expectEntry(.warning, category, "Couldn't make a placeholder: MediaError.unreadable")
        expectEntry(.debug, category, "Read the size of a photo: 1200×800")
        expectEntry(.warning, category, "Couldn't read the size of a photo: MediaError.exceedsDecodingLimits")
        expectNothingPersonal()
    }
}

// MARK: - Videos

extension LogCoverageTests {
    @Test func aTranscoderLogsEachVideoAndPosterFrame() async throws {
        let transcoder = VideoTranscoder(log: log)
        let clip = directory.file("zebra-clip.mp4")
        try await Fixtures.writeVideo(to: clip, width: 320, height: 240, frameCount: 10)
        let notAVideo = try directory.write(Data("zebra".utf8), to: "zebra-notes.mp4")
        let settings = VideoSettings(maximumDimension: 160, videoBitRate: 200_000)

        _ = try await transcoder.transcode(clip, to: directory.file("zebra-small.mp4"), settings: settings).output
        await #expect(throws: MediaError.fileAccessFailed) {
            try await transcoder.transcode(clip, to: clip, settings: settings).output
        }
        await #expect(throws: MediaError.unreadable) {
            try await transcoder.transcode(notAVideo, to: directory.file("zebra-none.mp4")).output
        }
        _ = try await transcoder.posterFrame(of: clip, maximumDimension: 100)
        await #expect(throws: MediaError.unreadable) { try await transcoder.posterFrame(of: notAVideo) }

        let category = "media.videos"
        expectEntry(.info, category, "Transcoding a video to H.264, at most 160 pixels and 200000 bits a second")
        expectEntry(.debug, category, "Read a video of 320×240")
        expectEntry(.debug, category, " ms, with sound false")
        expectEntry(.info, category, "Transcoded a video to 160×120")
        expectEntry(.warning, category, "Turned down a transcode: the destination is the source itself")
        expectEntry(.error, category, "A video transcode ended without a file: MediaError.fileAccessFailed")
        expectEntry(.warning, category, "A video transcode ended without a file: MediaError.unreadable")
        expectEntry(.debug, category, "Took a poster frame of 100×")
        expectEntry(.warning, category, "Couldn't take a poster frame: MediaError.unreadable")
        expectNothingPersonal()
    }
}

// MARK: - Reading files

extension LogCoverageTests {
    @Test func readingAFileIntoAValueLogsWhatWasReadAndWhatCouldNotBe() async throws {
        let note = directory.file("zebra-note.wav")
        try Fixtures.writeAudio(to: note, frameCount: 16_000) { _ in 0 }
        let clip = directory.file("zebra-clip.mp4")
        try await Fixtures.writeVideo(to: clip, width: 320, height: 240, frameCount: 10)
        let notAudio = try directory.write(Data("zebra".utf8), to: "zebra-notes.m4a")
        let notAVideo = try directory.write(Data("zebra".utf8), to: "zebra-notes.mp4")
        let missing = directory.file("zebra-missing.bin")

        _ = try await VoiceNoteDetails(contentsOf: note, barCount: 16, log: log)
        await #expect(throws: MediaError.unreadable) { try await VoiceNoteDetails(contentsOf: notAudio, log: log) }
        _ = try await VideoDetails(contentsOf: clip, log: log)
        await #expect(throws: MediaError.unreadable) { try await VideoDetails(contentsOf: notAVideo, log: log) }
        _ = try await ContentHash(contentsOf: notAudio, log: log)
        await #expect(throws: MediaError.fileAccessFailed) { try await ContentHash(contentsOf: missing, log: log) }

        expectEntry(.debug, "media.voice-notes", "Read a voice note of ")
        expectEntry(.debug, "media.voice-notes", " bytes, in 16 bars")
        expectEntry(.warning, "media.voice-notes", "Couldn't read a voice note: MediaError.unreadable")
        expectEntry(.debug, "media.videos", "Read the details of a video of 320×240, ")
        expectEntry(.warning, "media.videos", "Couldn't read a video's details: MediaError.unreadable")
        expectEntry(.debug, "media.hashes", "Hashed a file of 5 bytes")
        expectEntry(.error, "media.hashes", "Couldn't hash a file: MediaError.fileAccessFailed")
        expectNothingPersonal()
    }
}

// MARK: - Chunks

extension LogCoverageTests {
    @Test func aChunkerLogsTheManifestAndEachChunkItReads() async throws {
        let chunker = FileChunker(chunkSize: 256, log: log)
        let source = try directory.write(sampleBytes(1_000), to: "zebra-source.bin")
        let manifest = try await chunker.manifest(of: source).output
        _ = try chunker.chunk(0, of: source, manifest: manifest)
        #expect(throws: MediaError.chunkOutOfRange(index: 9)) { try chunker.chunk(9, of: source, manifest: manifest) }
        #expect(throws: MediaError.fileAccessFailed) {
            try chunker.chunk(0, of: directory.file("zebra-missing.bin"), manifest: manifest)
        }
        await #expect(throws: MediaError.fileAccessFailed) {
            try await chunker.manifest(of: directory.file("zebra-missing.bin")).output
        }
        try Data(repeating: 1, count: 1_000).write(to: source)
        #expect(throws: MediaError.chunkMismatch(index: 1)) { try chunker.chunk(1, of: source, manifest: manifest) }

        let category = "media.chunker"
        expectEntry(.info, category, "Making the manifest of a file in chunks of 256 bytes")
        expectEntry(.info, category, "Made the manifest of 1000 bytes in 4 chunks")
        expectEntry(.debug, category, "Read chunk 0 of 4, 256 bytes")
        expectEntry(.warning, category, "Turned down chunk 9: the manifest has 4")
        expectEntry(.error, category, "Couldn't read chunk 0: ")
        expectEntry(.error, category, "Couldn't make the manifest of a file: MediaError.fileAccessFailed")
        expectEntry(.error, category, "Chunk 1 no longer matches the manifest: the file changed since it was made")
        expectNothingPersonal()
    }

    /// A file of 1,000 bytes, its manifest in chunks of 256 bytes, and its chunks.
    func chunkedSource() async throws -> (manifest: ChunkManifest, chunks: [Chunk]) {
        let chunker = FileChunker(chunkSize: 256)
        let source = try directory.write(sampleBytes(1_000), to: "zebra-source.bin")
        let manifest = try await chunker.manifest(of: source).output
        let chunks = try (0..<manifest.chunkCount).map { index throws(MediaError) in
            try chunker.chunk(index, of: source, manifest: manifest)
        }
        return (manifest, chunks)
    }

    @Test func anAssemblerLogsEachChunkItTakesOrTurnsDown() async throws {
        let (manifest, chunks) = try await chunkedSource()
        let target = directory.file("zebra-target.bin")

        let assembler = try await ChunkAssembler(
            manifest: manifest, expecting: manifest.contentHash, file: target, maximumByteCount: 1 << 20, log: log
        )
        try await assembler.receive(chunks[0])
        try await assembler.receive(chunks[0])
        await #expect(throws: MediaError.chunkMismatch(index: 1)) {
            try await assembler.receive(Chunk(index: 1, data: Data(repeating: 0, count: 256)))
        }
        await #expect(throws: MediaError.chunkOutOfRange(index: 7)) {
            try await assembler.receive(Chunk(index: 7, data: Data()))
        }
        await #expect(throws: MediaError.incomplete) { try await assembler.finish() }
        for chunk in chunks.dropFirst() {
            try await assembler.receive(chunk)
        }
        try await assembler.finish()

        let category = "media.assembler"
        expectEntry(.debug, category, "Made a new file to put together")
        expectEntry(.info, category, "Putting together a file of 1000 bytes from 4 chunks")
        expectEntry(.debug, category, "Wrote chunk 0: 1 of 4 are in")
        expectEntry(.debug, category, "Chunk 0 is in already: ignored")
        expectEntry(.warning, category, "Turned down chunk 1: its bytes aren't the ones the manifest lists")
        expectEntry(.warning, category, "Turned down chunk 7: the manifest has 4")
        expectEntry(.warning, category, "Can't finish yet: 3 of 4 chunks are missing")
        expectEntry(.info, category, "Put together a file of 1000 bytes from 4 chunks")
        expectNothingPersonal()
    }

    @Test func anAssemblerLogsWhatItResumesAndTheManifestsAndFilesItCanNotUse() async throws {
        let (manifest, chunks) = try await chunkedSource()
        let target = directory.file("zebra-target.bin")
        let limit = 1 << 20
        let filler = try await ChunkAssembler(
            manifest: manifest, expecting: manifest.contentHash, file: target, maximumByteCount: limit
        )
        for chunk in chunks {
            try await filler.receive(chunk)
        }

        _ = try await ChunkAssembler(
            manifest: manifest, expecting: manifest.contentHash, file: target, maximumByteCount: limit, log: log
        )
        await #expect(throws: MediaError.exceedsByteLimit) {
            try await ChunkAssembler(
                manifest: manifest, expecting: manifest.contentHash, file: target, maximumByteCount: 10, log: log
            )
        }
        await #expect(throws: MediaError.fileAccessFailed) {
            let nowhere = directory.file("zebra-missing").appending(path: "zebra-target.bin")
            return try await ChunkAssembler(
                manifest: manifest, expecting: manifest.contentHash, file: nowhere, maximumByteCount: limit, log: log
            )
        }
        let forged = try ChunkManifest(
            byteCount: manifest.byteCount,
            chunkSize: manifest.chunkSize,
            chunkHashes: manifest.chunkHashes,
            contentHash: ContentHash(of: Data("zebra".utf8))
        )
        await #expect(throws: MediaError.contentMismatch) {
            try await ChunkAssembler(
                manifest: forged, expecting: manifest.contentHash, file: target, maximumByteCount: limit, log: log
            )
        }

        let category = "media.assembler"
        expectEntry(.info, category, "Resuming a file: 4 of 4 chunks are in it already")
        expectEntry(.warning, category, "Turned down a manifest of 1000 bytes: the largest file taken is 10")
        expectEntry(.error, category, "Couldn't open the file to put together: MediaError.fileAccessFailed")
        expectEntry(.warning, category, "Turned down a manifest: it isn't for the file expected")
        expectNothingPersonal()
    }

    @Test func anAssemblerLogsAFileThatIsNotTheOneItsManifestLists() async throws {
        let (manifest, _) = try await chunkedSource()
        // A forged manifest that keeps the expected whole hash passes until the file is checked at the end.
        let reversed = try directory.write(Data(sampleBytes(1_000).reversed()), to: "zebra-reversed.bin")
        let chunker = FileChunker(chunkSize: 256)
        let reversedManifest = try await chunker.manifest(of: reversed).output
        let keptHash = try ChunkManifest(
            byteCount: reversedManifest.byteCount,
            chunkSize: reversedManifest.chunkSize,
            chunkHashes: reversedManifest.chunkHashes,
            contentHash: manifest.contentHash
        )
        let mismatched = try await ChunkAssembler(
            manifest: keptHash,
            expecting: manifest.contentHash,
            file: directory.file("zebra-mismatched.bin"),
            maximumByteCount: 1 << 20,
            log: log
        )
        for index in 0..<keptHash.chunkCount {
            try await mismatched.receive(chunker.chunk(index, of: reversed, manifest: reversedManifest))
        }
        await #expect(throws: MediaError.contentMismatch) { try await mismatched.finish() }

        expectEntry(.error, "media.assembler", "The whole file doesn't match the manifest's hash: it can't be used")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMedia")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /media(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// file's name or path, or a run of hex digits as long as part of an identifier or a hash.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let showsFile = entry.message.lowercased().contains("zebra") || entry.message.contains("/")
            #expect(showsFile == false, "\(entry.message)", sourceLocation: sourceLocation)
            // A hash or an identifier in the clear shows eight or more hex digits in a row, with a letter among them,
            // which a number, such as a byte count or a duration, never has.
            let showsHash = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsHash == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "PhotoProcessor": "media.photos",
        "VideoTranscoder": "media.videos",
        "FileChunker": "media.chunker",
        "ChunkAssembler": "media.assembler",
        "VideoDetails": "media.videos",
        "VoiceNoteDetails": "media.voice-notes",
        "ContentHash": "media.hashes"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "MediaOperation": "A value that runs work and reports its progress: the work it runs logs.",
        "MediaError": "A value: the error this kit throws, which each part logs by its case at its own level.",
        "MediaKind": "A value.",
        "MediaDescriptor": "A value and its encoding: pure value code, whose callers log what they send.",
        "ImageFormat": "A value.",
        "ImageEncoding": "A value.",
        "ImageSource": "A value whose bytes and file name stay out of logs: the processor logs only where it is.",
        "EncodedImage": "A value: the processor logs its size and byte count.",
        "MetadataPolicy": "A value.",
        "PixelSize": "A value: maths on sizes.",
        "DecodingLimits": "A value: a rule the processor and transcoder check, logging what it turns down.",
        "PhotoSettings": "A value.",
        "PreparedPhoto": "A value: the processor logs what it holds by size.",
        "PhotoHost": "A seam: the hosts behind it, in the kits that hold them, log what they publish and take down.",
        "HostedPhoto": "A value whose addresses and hashes stay out of logs: the host that made it logs its size.",
        "InMemoryPhotoHost": "A stand-in for tests and previews: like NamusKitTesting's fakes, it doesn't log.",
        "Placeholder": "A value: a tiny image and its encoding, made by the processor, which logs it.",
        "VideoCodec": "A value.",
        "VideoSettings": "A value: settings and the maths of a byte limit.",
        "VoiceNoteSettings": "A value.",
        "Waveform": """
            A value and its maths on audio levels: the recording it's measured from is read by \
            VoiceNoteDetails, which logs it.
            """,
        "ChunkManifest": "A value and its encoding: pure value code.",
        "Chunk": "A value whose bytes stay out of logs: the chunker and the assembler log its number."
    ]
}
