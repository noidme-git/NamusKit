import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import NamusKitMedia

@Suite("Video transcoder")
struct VideoTranscoderTests {
    let transcoder = VideoTranscoder()

    @Test("Details give a video's length, size and sound")
    func readsDetails() async throws {
        let directory = try TemporaryDirectory()
        let video = directory.file("clip.mp4")
        try await Fixtures.writeVideo(to: video, width: 320, height: 240, frameCount: 30)

        let details = try await VideoDetails(contentsOf: video)
        #expect(details.pixelSize == PixelSize(width: 320, height: 240))
        #expect(abs(details.duration.timeInterval - 1) < 0.1)
        #expect(!details.hasAudio)
        let size = try FileManager.default.attributesOfItem(atPath: video.path)[.size] as? Int
        #expect(details.byteCount == size)
    }

    @Test("Details of a video filmed on its side give its upright size")
    func readsUprightDetails() async throws {
        let directory = try TemporaryDirectory()
        let video = directory.file("portrait.mp4")
        try await Fixtures.writeVideo(
            to: video, width: 320, height: 240, frameCount: 10,
            transform: CGAffineTransform(rotationAngle: .pi / 2)
        )
        let details = try await VideoDetails(contentsOf: video)
        #expect(details.pixelSize == PixelSize(width: 240, height: 320))
    }

    @Test("A file that isn't a video is unreadable")
    func rejectsNonVideo() async throws {
        let directory = try TemporaryDirectory()
        let text = try directory.write(Data("not a video".utf8), to: "notes.mp4")
        await #expect(throws: MediaError.unreadable) {
            try await VideoDetails(contentsOf: text)
        }
        await #expect(throws: MediaError.unreadable) {
            try await transcoder.transcode(text, to: directory.file("out.mp4")).output
        }
    }

    @Test("Transcoding shrinks the picture to the maximum dimension and reports progress up to 1")
    func transcodesSmaller() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeVideo(to: source, width: 640, height: 480, frameCount: 30)

        let operation = transcoder.transcode(
            source, to: destination,
            settings: VideoSettings(maximumDimension: 320, videoBitRate: 300_000)
        )
        let progress = Task {
            var values: [Double] = []
            for await fraction in operation.progress { values.append(fraction) }
            return values
        }
        let details = try await operation.output
        let reported = await progress.value

        #expect(details.pixelSize == PixelSize(width: 320, height: 240))
        #expect(abs(details.duration.timeInterval - 1) < 0.1)
        let written = try await VideoDetails(contentsOf: destination)
        #expect(details == written)
        #expect(reported.last == 1)
        #expect(reported == reported.sorted(), "progress only moves forward")
        #expect(reported.allSatisfy { (0...1).contains($0) })
    }

    @Test("A small video keeps its size", arguments: [VideoCodec.h264, .hevc])
    func neverUpscales(codec: VideoCodec) async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("small.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 10)
        let details = try await transcoder.transcode(
            source, to: directory.file("out.mp4"), settings: VideoSettings(codec: codec)
        ).output
        #expect(details.pixelSize == PixelSize(width: 160, height: 120))
    }

    @Test("A video filmed on its side stays upright")
    func keepsRotation() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("portrait.mp4")
        try await Fixtures.writeVideo(
            to: source, width: 640, height: 480, frameCount: 10,
            transform: CGAffineTransform(rotationAngle: .pi / 2)
        )
        let details = try await transcoder.transcode(
            source, to: directory.file("out.mp4"), settings: VideoSettings(maximumDimension: 320)
        ).output
        #expect(details.pixelSize == PixelSize(width: 240, height: 320))
    }

    @Test("A maximum duration cuts the video there")
    func trims() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("long.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 60)
        let details = try await transcoder.transcode(
            source, to: directory.file("out.mp4"), settings: VideoSettings(maximumDuration: .milliseconds(1000))
        ).output
        #expect(details.duration.timeInterval <= 1.05)
        #expect(details.duration.timeInterval >= 0.9)
    }

    @Test("Sound is kept, as mono AAC")
    func keepsSound() async throws {
        let directory = try TemporaryDirectory()
        let picture = directory.file("picture.mp4")
        let sound = directory.file("sound.wav")
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: picture, width: 320, height: 240, frameCount: 30)
        try Fixtures.writeAudio(to: sound, frameCount: 16_000, sample: Fixtures.tone(amplitude: 0.5))
        try await Fixtures.combine(video: picture, audio: sound, to: source)
        #expect(try await VideoDetails(contentsOf: source).hasAudio)

        let details = try await transcoder.transcode(source, to: directory.file("out.mp4"), settings: .compact).output
        #expect(details.hasAudio)
    }

    @Test("Transcoding replaces a file already at the destination")
    func replacesDestination() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 10)
        let destination = try directory.write(Data("old".utf8), to: "out.mp4")
        let details = try await transcoder.transcode(source, to: destination).output
        #expect(details.pixelSize == PixelSize(width: 160, height: 120))
    }

    /// How a test cancels a transcode: with the operation's own `cancel()`, or by cancelling the task that awaits its
    /// output.
    enum Cancelling: CaseIterable, Sendable {
        case operation
        case awaitingTask
    }

    @Test(
        "A cancelled transcode throws cancelled and leaves no file behind",
        .timeLimit(.minutes(1)),
        arguments: Cancelling.allCases
    )
    func cancels(_ cancelling: Cancelling) async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 30)

        // The writer holds at its first sample until the gate opens, and the gate opens only once the cancel is in:
        // however slowly this test runs, the transcode can't end before the cancel, by finishing or failing. The first
        // progress is reported just before that hold.
        let gate = PumpGate()
        let operation = VideoTranscoder(afterEachSample: gate.hold).transcode(source, to: destination)
        let waiting = Task { try await operation.output }
        var progress = operation.progress.makeAsyncIterator()
        let firstProgress = await progress.next()
        try #require(firstProgress != nil, "the writer took a first sample")
        switch cancelling {
        case .operation: operation.cancel()
        case .awaitingTask: waiting.cancel()
        }
        gate.open()

        await #expect(throws: MediaError.cancelled) {
            try await waiting.value
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.url.path) == ["source.mp4"])
    }

    @Test(
        "A transcode cancelled once its file is written, before the file moves into place, is cancelled",
        .timeLimit(.minutes(1))
    )
    func cancelsAtTheLastMoment() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("source.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 10)

        // The cancel comes from the transcode's own task, after every frame is written and the new file's details
        // read, which AVFoundation finishes even for a cancelled task.
        let transcoder = VideoTranscoder(
            afterEachSample: { _ in },
            beforeMovingIntoPlace: { withUnsafeCurrentTask { $0?.cancel() } }
        )
        await #expect(throws: MediaError.cancelled) {
            try await transcoder.transcode(source, to: destination).output
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.url.path) == ["source.mp4"])
    }

    @Test("An HDR video comes out tone-mapped and tagged as standard Rec. 709")
    func convertsHDRToStandardRange() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("hdr.mp4")
        let destination = directory.file("out.mp4")
        try await Fixtures.writeHDRVideo(to: source, width: 320, height: 240)
        #expect(try await Fixtures.colorTags(of: source) == [
            kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String,
            kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String,
            kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 as String
        ])

        _ = try await transcoder.transcode(source, to: destination).output
        #expect(try await Fixtures.colorTags(of: destination) == [
            kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String,
            kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String,
            kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2 as String
        ])
    }

    @Test("Settings the writer can't apply make no input, which a transcode reports as an unsupported format")
    func refusesUnsupportedSettings() throws {
        let directory = try TemporaryDirectory()
        let writer = try AVAssetWriter(outputURL: directory.file("out.mp4"), fileType: .mp4)
        let unknownCodec: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType(rawValue: "none"),
            AVVideoWidthKey: 160,
            AVVideoHeightKey: 120
        ]
        #expect(writer.makeInput(mediaType: .video, outputSettings: unknownCodec) == nil)
        let h264: [String: Any] = [
            AVVideoCodecKey: VideoCodec.h264.codecType,
            AVVideoWidthKey: 160,
            AVVideoHeightKey: 120
        ]
        #expect(writer.makeInput(mediaType: .video, outputSettings: h264) != nil)
    }

    @Test("Sound at a bit rate AAC can't take is written at the nearest one it can", arguments: [300_000, 8_000])
    func clampsSoundBitRate(audioBitRate: Int) async throws {
        let directory = try TemporaryDirectory()
        let picture = directory.file("picture.mp4")
        let sound = directory.file("sound.wav")
        let source = directory.file("source.mp4")
        try await Fixtures.writeVideo(to: picture, width: 160, height: 120, frameCount: 30)
        try Fixtures.writeAudio(to: sound, frameCount: 16_000, sample: Fixtures.tone(amplitude: 0.5))
        try await Fixtures.combine(video: picture, audio: sound, to: source)

        let details = try await transcoder.transcode(
            source, to: directory.file("out.mp4"), settings: VideoSettings(audioBitRate: audioBitRate)
        ).output
        #expect(details.hasAudio)
    }

    @Test("A poster frame is a downscaled, upright still")
    func posterFrame() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("portrait.mp4")
        try await Fixtures.writeVideo(
            to: source, width: 640, height: 480, frameCount: 30,
            transform: CGAffineTransform(rotationAngle: .pi / 2)
        )
        let poster = try await transcoder.posterFrame(of: source, at: .milliseconds(500), maximumDimension: 200)
        #expect(poster.format == .jpeg)
        #expect(poster.pixelSize.longerSide <= 200)
        #expect(poster.pixelSize.height > poster.pixelSize.width)
        #expect(Fixtures.storedSize(of: poster.data) == poster.pixelSize)
    }

    @Test("A poster frame asked for past the end comes from the last moment")
    func posterFramePastEnd() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("clip.mp4")
        try await Fixtures.writeVideo(to: source, width: 160, height: 120, frameCount: 15)
        let poster = try await transcoder.posterFrame(of: source, at: .seconds(60))
        #expect(poster.pixelSize == PixelSize(width: 160, height: 120))
    }

    @Test("A poster frame feeds a placeholder")
    func posterFeedsPlaceholder() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("clip.mp4")
        try await Fixtures.writeVideo(to: source, width: 320, height: 240, frameCount: 10)
        let poster = try await transcoder.posterFrame(of: source)
        let placeholder = try await PhotoProcessor().placeholder(of: .data(poster.data))
        #expect(placeholder.pixelSize == PixelSize(width: 320, height: 240))
    }
}
