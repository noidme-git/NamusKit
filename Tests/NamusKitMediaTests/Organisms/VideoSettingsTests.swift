import AVFoundation
import CoreGraphics
import NamusKitCoreTesting
import Testing
@testable import NamusKitMedia

@Suite("Transcode internals", .timeLimit(.minutes(1)))
struct TranscodeInternalsTests {
    @Test("The pumping ends once every track finishes")
    func completesWhenAllFinish() async {
        let completion = PumpCompletion(trackCount: 2)
        completion.finish(1)
        #expect(!completion.hasFinished(0))
        #expect(completion.hasFinished(1))
        let waiting = Task { await completion.wait() }
        #expect(await eventually { completion.isWaiting })
        completion.finish(0)
        #expect(!completion.isWaiting, "the wait ended with the last track")
        #expect(completion.allFinished)
        await waiting.value
        await completion.wait()
        #expect(!completion.isWaiting, "a wait after every track has finished returns at once")
    }

    @Test("Stopping asks every track to finish, and the wait still ends only once each has")
    func stopWaitsForEveryTrack() async {
        let completion = PumpCompletion(trackCount: 2)
        let waiting = Task { await completion.wait() }
        #expect(await eventually { completion.isWaiting })
        completion.stop()
        #expect(completion.isStopping)
        #expect(completion.isWaiting, "a stop doesn't end the wait")
        #expect(!completion.hasFinished(0))
        completion.finish(0)
        completion.finish(0)
        #expect(completion.isWaiting, "a track still reading keeps the reader from being cancelled")
        #expect(!completion.hasFinished(1))
        completion.finish(1)
        #expect(!completion.isWaiting, "the wait ended with the last track")
        await waiting.value
        #expect(completion.allFinished)
    }

    @Test("AAC bit rates snap to the nearest the encoder lists, the lower on a tie")
    func snapsBitRates() {
        let rates = AACBitRates(ranges: [16_000...16_000, 24_000...32_000, 64_000...64_000])
        #expect(rates.nearest(to: 8_000) == 16_000)
        #expect(rates.nearest(to: 28_000) == 28_000)
        #expect(rates.nearest(to: 48_000) == 32_000)
        #expect(rates.nearest(to: 56_000) == 64_000)
        #expect(rates.nearest(to: 300_000) == 64_000)
    }

    @Test("This system's AAC encoder lists the rates it takes for mono sound")
    func readsEncoderBitRates() throws {
        let rates = try #require(AACBitRates(sampleRate: 44_100, channelCount: 1))
        #expect(!rates.ranges.isEmpty)
        #expect(rates.ranges.contains { $0.contains(rates.nearest(to: 300_000)) })
    }
}

@Suite("Video settings")
struct VideoSettingsTests {
    @Test("Limiting to a byte count lowers the picture's bit rate to fit, leaving room for sound and the container")
    func limitsBitRate() {
        let settings = VideoSettings.standard.limited(toByteCount: 5_000_000, duration: .seconds(60))
        // 5 MB over a minute is 666,667 bps; 95% of it, less 64 kbps of sound.
        #expect(settings.videoBitRate == 569_333)
        #expect(settings.audioBitRate == 64_000)
        #expect(settings.maximumDimension == VideoSettings.standard.maximumDimension)
    }

    @Test("Limiting a video cut short works the bit rate out for the length that's written")
    func limitsForWrittenLength() {
        let settings = VideoSettings(maximumDuration: .seconds(30))
            .limited(toByteCount: 5_000_000, duration: .seconds(300))
        // 5 MB over 30 seconds is 1,333,333 bps; 95% of it, less 64 kbps of sound.
        #expect(settings.videoBitRate == 1_202_666)
    }

    @Test("Limiting never raises the bit rate")
    func neverRaises() {
        let settings = VideoSettings.standard.limited(toByteCount: 100_000_000, duration: .seconds(10))
        #expect(settings.videoBitRate == VideoSettings.standard.videoBitRate)
    }

    @Test("Limiting stops at the lowest bit rate, and leaves a zero duration alone")
    func floors() {
        #expect(VideoSettings.standard.limited(toByteCount: 1000, duration: .seconds(600)).videoBitRate == 100_000)
        #expect(VideoSettings.standard.limited(toByteCount: 1000, duration: .zero) == .standard)
    }

    @Test("The encoded size fits the maximum, keeps its shape and is even on both sides", arguments: [
        (CGSize(width: 1920, height: 1080), 1280, PixelSize(width: 1280, height: 720)),
        (CGSize(width: 1080, height: 1920), 854, PixelSize(width: 480, height: 854)),
        (CGSize(width: 321, height: 241), 1280, PixelSize(width: 320, height: 240)),
        (CGSize(width: 1, height: 1), 1280, PixelSize(width: 2, height: 2))
    ])
    func encodedSize(natural: CGSize, maximum: Int, expected: PixelSize) {
        #expect(VideoSettings(maximumDimension: maximum).encodedSize(of: natural) == expected)
    }
}
