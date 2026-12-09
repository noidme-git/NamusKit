import AVFoundation
import Foundation
import NamusKitCore

/// How loud a recording is along its length, as a row of bars: what a voice note's bubble draws before it plays.
///
/// Each bar is a level from 0 (silence) to 1 (the loudest bar). Levels are kept to 256 steps, one byte each, so a
/// waveform takes as many bytes as it has bars in a ``MediaDescriptor`` and comes back from one unchanged.
public struct Waveform: Sendable, Hashable {
    /// The most bars a waveform may have.
    public static let maximumBarCount = 1024

    /// Each bar's level, one byte from 0 to 255.
    let samples: [UInt8]

    /// A waveform of `levels`, each clamped to 0...1 and kept to 256 steps.
    ///
    /// - Precondition: There are at most ``maximumBarCount`` levels.
    public init(levels: [Float]) {
        precondition(levels.count <= Self.maximumBarCount, "A waveform has at most \(Self.maximumBarCount) bars")
        samples = levels.map { level in
            UInt8((level.isFinite ? min(1, max(0, level)) : 0) * 255 + 0.5)
        }
    }

    /// A waveform of one byte per bar.
    init(samples: [UInt8]) {
        self.samples = samples
    }

    /// Each bar's level, from 0 to 1, in order.
    public var levels: [Float] {
        samples.map { Float($0) / 255 }
    }

    /// How many bars it has.
    public var barCount: Int {
        samples.count
    }

    /// The same waveform drawn with `barCount` bars: neighbouring bars merged by their loudest, or bars repeated, so
    /// it fits the space a view has.
    ///
    /// - Precondition: `barCount` is larger than zero and at most ``maximumBarCount``.
    public func resampled(toBarCount barCount: Int) -> Waveform {
        precondition((1...Self.maximumBarCount).contains(barCount), "A bar count must be within 1...1024")
        guard !samples.isEmpty else { return Waveform(samples: Array(repeating: 0, count: barCount)) }
        let resampled = (0..<barCount).map { bar in
            let start = bar * samples.count / barCount
            let end = max(start + 1, (bar + 1) * samples.count / barCount)
            return samples[start..<min(end, samples.count)].max() ?? 0
        }
        return Waveform(samples: resampled)
    }
}

extension Waveform {
    /// The waveform of `file`, in `barCount` bars of each stretch's root-mean-square level, scaled
    /// so the loudest bar is 1. Read a block at a time, so a long recording never sits in memory whole.
    static func analyzing(_ file: AVAudioFile, barCount: Int) throws(MediaError) -> Waveform {
        let frameCount = Int(file.length)
        guard frameCount > 0 else { return Waveform(samples: Array(repeating: 0, count: barCount)) }
        let format = file.processingFormat
        let blockFrames: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockFrames) else { throw .unreadable }

        var sums = [Double](repeating: 0, count: barCount)
        var counts = [Int](repeating: 0, count: barCount)
        var frame = 0
        file.framePosition = 0
        while frame < frameCount {
            try MediaError.checkCancellation()
            do { try file.read(into: buffer, frameCount: blockFrames) } catch { throw .unreadable }
            let read = Int(buffer.frameLength)
            guard read > 0, let channels = buffer.floatChannelData else { break }
            let channelCount = Int(format.channelCount)
            for offset in 0..<read {
                var sample: Float = 0
                for channel in 0..<channelCount {
                    sample += channels[channel][offset]
                }
                sample /= Float(channelCount)
                let bar = min(barCount - 1, (frame + offset) * barCount / frameCount)
                sums[bar] += Double(sample * sample)
                counts[bar] += 1
            }
            frame += read
        }

        var levels = [Float](repeating: 0, count: barCount)
        var previous: Float = 0
        for bar in 0..<barCount {
            // A recording shorter than its bars leaves some bars without a frame; they repeat the bar before.
            previous = counts[bar] > 0 ? Float((sums[bar] / Double(counts[bar])).squareRoot()) : previous
            levels[bar] = previous
        }
        if let loudest = levels.max(), loudest > 0 {
            levels = levels.map { $0 / loudest }
        }
        return Waveform(levels: levels)
    }
}

/// What a recorded voice note holds: how long it runs, its waveform, and how large it is.
public struct VoiceNoteDetails: Sendable, Hashable {
    /// How long it runs.
    public var duration: Duration
    /// How loud it is along its length.
    public var waveform: Waveform
    /// The file's size, in bytes.
    public var byteCount: Int

    /// Details of a voice note that runs for `duration`, with `waveform`, taking `byteCount` bytes.
    public init(duration: Duration, waveform: Waveform, byteCount: Int) {
        self.duration = duration
        self.waveform = waveform
        self.byteCount = byteCount
    }

    /// The details of the audio file at `url`, with a waveform of `barCount` bars.
    ///
    /// A silent recording has a waveform of zeros.
    ///
    /// - Parameters:
    ///   - url: The recording.
    ///   - barCount: How many bars the waveform has.
    ///   - log: Where to write what was read, or why it couldn't be, under "media.voice-notes": its length, size and
    ///     bars, never the file's name or what it holds.
    /// - Throws: ``MediaError/unreadable`` when it isn't audio, ``MediaError/fileAccessFailed`` when the file can't be
    ///   read, and ``MediaError/cancelled``.
    /// - Precondition: `barCount` is larger than zero and at most ``Waveform/maximumBarCount``.
    @concurrent
    public init(contentsOf url: URL, barCount: Int = 64, log: Log = .disabled) async throws(MediaError) {
        precondition((1...Waveform.maximumBarCount).contains(barCount), "A bar count must be within 1...1024")
        var log = log
        log.category = "media.voice-notes"
        do throws(MediaError) {
            self = try Self.read(url, barCount: barCount)
        } catch {
            log.write("Couldn't read a voice note: \(error)", at: error.logLevel)
            throw error
        }
        log.debug("""
            Read a voice note of \(duration.wholeMilliseconds) ms, \(byteCount) bytes, in \(waveform.barCount) bars
            """)
    }

    /// The details of the audio file at `url`, as ``init(contentsOf:barCount:log:)`` describes.
    private static func read(_ url: URL, barCount: Int) throws(MediaError) -> VoiceNoteDetails {
        let byteCount = try FileReading.byteCount(of: url)
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw .unreadable }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { throw .unreadable }
        let waveform = try Waveform.analyzing(file, barCount: barCount)
        return VoiceNoteDetails(
            duration: .seconds(Double(file.length) / sampleRate),
            waveform: waveform,
            byteCount: byteCount
        )
    }
}
