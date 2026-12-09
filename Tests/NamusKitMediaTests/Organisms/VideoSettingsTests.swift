import AVFoundation
import CoreGraphics
import Testing
@testable import NamusKitMedia

@Suite("Transcode internals")
struct TranscodeInternalsTests {
    @Test("The pumping ends once every track finishes")
    func completesWhenAllFinish() async {
        await withCheckedContinuation { continuation in
            let completion = PumpCompletion(trackCount: 2, continuation: continuation)
            completion.finishOne()
            #expect(!completion.isStopped)
            completion.finishOne()
            #expect(completion.isStopped)
        }
    }

    @Test("One track failing ends the pumping at once, and later calls do nothing")
    func stopsOnFailure() async {
        await withCheckedContinuation { continuation in
            let completion = PumpCompletion(trackCount: 2, continuation: continuation)
            // The other track is never asked for more, so it never finishes.
            completion.stop()
            #expect(completion.isStopped)
            completion.finishOne()
            completion.stop()
        }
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
