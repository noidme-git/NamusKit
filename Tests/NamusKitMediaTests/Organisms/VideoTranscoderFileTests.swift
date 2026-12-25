import CoreGraphics
import Foundation
import NamusKitCoreTesting
import Synchronization
import Testing
@testable import NamusKitMedia

@Suite("Video transcoder files")
struct VideoTranscoderFileTests {
    let transcoder = VideoTranscoder()

    /// The names of the files left in `directory`, sorted, hidden ones included.
    static func leftovers(in directory: TemporaryDirectory) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.url.path).sorted()
    }

    @Test(
        "Cancelling while frames are being written throws cancelled and leaves no file behind",
        .timeLimit(.minutes(1))
    )
    func cancelsWhilePumping() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeVideo(to: source, width: 64, height: 48, frameCount: 30)

        let gate = PumpGate()
        let operation = VideoTranscoder(afterEachSample: gate.hold).transcode(source, to: destination)
        #expect(await eventually { gate.isHolding })
        operation.cancel()
        gate.open()

        await #expect(throws: MediaError.cancelled) {
            try await operation.output
        }
        var seen: [Double] = []
        for await fraction in operation.progress { seen.append(fraction) }
        #expect(!seen.contains(1), "the work never finished")
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["source.mp4"])
    }

    @Test(
        "Cancelling a video with sound while it's written waits for both tracks and leaves no file",
        .timeLimit(.minutes(1))
    )
    func cancelsWithSound() async throws {
        let directory = try TemporaryDirectory()
        let picture = directory.file("picture.mp4")
        let sound = directory.file("sound.wav")
        let source = directory.file("source.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeVideo(to: picture, width: 64, height: 48, frameCount: 90)
        try Fixtures.writeAudio(to: sound, frameCount: 48_000, sample: Fixtures.tone(amplitude: 0.5))
        try await Fixtures.combine(video: picture, audio: sound, to: source)
        try FileManager.default.removeItem(at: picture)
        try FileManager.default.removeItem(at: sound)
        #expect(try await VideoDetails(contentsOf: source).hasAudio, "the transcode pumps two tracks")

        // One track holds at its first sample while the other goes on: a stopped track must leave its sibling free
        // to finish on its own queue. If one were left blocked, or the reader cancelled while it reads, this would
        // hang to the time limit or crash.
        let gate = PumpGate()
        let operation = VideoTranscoder(afterEachSample: gate.hold).transcode(source, to: destination)
        #expect(await eventually { gate.isHolding })
        operation.cancel()
        gate.open()

        await #expect(throws: MediaError.cancelled) {
            try await operation.output
        }
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["source.mp4"])
    }

    #if os(macOS)
    // Exit tests run only where a test can start another process.
    @Test(
        "A transcode whose file stops growing partway throws fileAccessFailed and leaves nothing behind",
        .timeLimit(.minutes(1))
    )
    func writerFailingPartwayEnds() async {
        // In a process of its own, as a limit on the size of the files a process writes holds for all of it. The
        // writer fails while its tracks wait for it to ask for more, and the transcode must still end.
        await #expect(processExitsWith: .success) {
            let directory = try TemporaryDirectory()
            let source = directory.file("source.mp4")
            try await Fixtures.writeVideo(to: source, width: 320, height: 240, frameCount: 150)
            // A write past the limit then fails as a full disk does, instead of ending the process.
            signal(SIGXFSZ, SIG_IGN)
            var limit = rlimit()
            getrlimit(RLIMIT_FSIZE, &limit)
            limit.rlim_cur = 50_000
            setrlimit(RLIMIT_FSIZE, &limit)

            do throws(MediaError) {
                _ = try await VideoTranscoder().transcode(source, to: directory.file("out.mp4")).output
                exit(EXIT_FAILURE)
            } catch {
                let leftovers = try Self.leftovers(in: directory)
                exit(error == .fileAccessFailed && leftovers == ["source.mp4"] ? EXIT_SUCCESS : EXIT_FAILURE)
            }
        }
    }
    #endif

    @Test("A video can't be written over itself, so the original stays")
    func refusesSameFile() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 10)
        let original = try Data(contentsOf: source)
        let sameFile = directory.url.appending(path: "elsewhere/../source.mp4")

        for destination in [source, sameFile] {
            await #expect(throws: MediaError.fileAccessFailed) {
                try await transcoder.transcode(source, to: destination).output
            }
        }
        #expect(try Data(contentsOf: source) == original)
    }

    @Test("A transcode that fails or is cancelled keeps the file already at the destination")
    func keepsOldFileOnFailure() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 60)
        let destination = try directory.write(Data("old".utf8), to: "out.mp4")
        let text = try directory.write(Data("not a video".utf8), to: "notes.mp4")

        await #expect(throws: MediaError.unreadable) {
            try await transcoder.transcode(text, to: destination).output
        }
        let cancelled = transcoder.transcode(source, to: destination)
        cancelled.cancel()
        await #expect(throws: MediaError.cancelled) { try await cancelled.output }

        #expect(try Data(contentsOf: destination) == Data("old".utf8))
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["notes.mp4", "out.mp4", "source.mp4"])
    }

    @Test("A video whose frames stop partway through the file is unreadable, not an encoding failure")
    func cutOffSourceIsUnreadable() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeCutOffVideo(to: source, width: 160, height: 120, frameCount: 300, keptFraction: 0.5)
        #expect(try await VideoDetails(contentsOf: source).duration == .seconds(10), "its index is whole")

        await #expect(throws: MediaError.unreadable) {
            try await transcoder.transcode(source, to: directory.file("out.mp4")).output
        }
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["source.mp4"])
    }

    @Test("A video whose picture is past the decoding limits is refused before a frame is decoded")
    func refusesOversizedVideo() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 10)
        let limited = VideoTranscoder(limits: DecodingLimits(maximumDimension: 100, maximumPixelCount: 100_000))

        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await limited.transcode(source, to: directory.file("out.mp4")).output
        }
        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await limited.posterFrame(of: source)
        }
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["source.mp4"])
    }

    @Test("A video its transform shrinks as it plays is checked at the size its frames are decoded")
    func refusesVideoShrunkAsItPlays() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(
            to: source, width: 160, height: 120, frameCount: 10,
            transform: CGAffineTransform(scaleX: 0.5, y: 0.5)
        )
        #expect(try await VideoDetails(contentsOf: source).pixelSize == PixelSize(width: 80, height: 60))
        let limited = VideoTranscoder(limits: DecodingLimits(maximumDimension: 100, maximumPixelCount: 100_000))

        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await limited.transcode(source, to: directory.file("out.mp4")).output
        }
        await #expect(throws: MediaError.exceedsDecodingLimits) {
            try await limited.posterFrame(of: source)
        }
        let leftovers = try Self.leftovers(in: directory)
        #expect(leftovers == ["source.mp4"])

        let atTheLimits = VideoTranscoder(limits: DecodingLimits(maximumDimension: 160, maximumPixelCount: 160 * 120))
        _ = try await atTheLimits.posterFrame(of: source)
    }
}

/// Holds a transcode at the first sample the writer takes until the test opens it, so a test acts while frames are
/// being written however fast the machine runs the transcode.
final class PumpGate: Sendable {
    private let hasArrived = Mutex(false)
    private let opening = DispatchSemaphore(value: 0)

    /// Whether a track has reached the gate: it holds there until ``open()``.
    var isHolding: Bool {
        hasArrived.withLock { $0 }
    }

    /// The transcoder's hook, on a track's own queue after each sample: the first call waits there until ``open()``,
    /// and every later one passes.
    func hold(_ track: Int) {
        let isFirst = hasArrived.withLock { hasArrived in
            defer { hasArrived = true }
            return !hasArrived
        }
        if isFirst {
            opening.wait()
        }
    }

    /// Lets the held track go on.
    func open() {
        opening.signal()
    }
}
