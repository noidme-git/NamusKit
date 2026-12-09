import AudioToolbox

/// The bit rates this system's AAC encoder takes for one pairing of sample rate and channel count, asked of the
/// encoder itself, since they vary with both: mono at 24 kHz takes far less than stereo at 48 kHz.
struct AACBitRates: Sendable, Equatable {
    /// The bit rates, as the encoder lists them: single values or spans, in bits per second.
    let ranges: [ClosedRange<Int>]

    /// The rates the encoder takes for `channelCount` channels at `sampleRate`, or nil when it can't say.
    init?(sampleRate: Double, channelCount: Int) {
        guard sampleRate > 0, channelCount > 0 else { return nil }
        let channels = UInt32(channelCount)
        let bytesPerFrame = UInt32(MemoryLayout<Float32>.size) * channels
        var input = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame,
            mFramesPerPacket: 1,
            mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: channels,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var output = AudioStreamBasicDescription()
        output.mSampleRate = sampleRate
        output.mFormatID = kAudioFormatMPEG4AAC
        output.mChannelsPerFrame = channels
        output.mFramesPerPacket = 1024

        var created: AudioConverterRef?
        guard AudioConverterNew(&input, &output, &created) == noErr, let converter = created else { return nil }
        defer { AudioConverterDispose(converter) }
        let property = kAudioConverterApplicableEncodeBitRates
        var size: UInt32 = 0
        guard AudioConverterGetPropertyInfo(converter, property, &size, nil) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioValueRange>.stride
        guard count > 0 else { return nil }
        var values = [AudioValueRange](repeating: AudioValueRange(), count: count)
        guard AudioConverterGetProperty(converter, property, &size, &values) == noErr else { return nil }
        let ranges = values.prefix(Int(size) / MemoryLayout<AudioValueRange>.stride).compactMap { value in
            value.mMinimum <= value.mMaximum && value.mMinimum > 0
                ? Int(value.mMinimum)...Int(value.mMaximum)
                : nil
        }
        guard !ranges.isEmpty else { return nil }
        self.ranges = ranges
    }

    /// The rates `ranges` lists, for tests and other encoders' tables.
    init(ranges: [ClosedRange<Int>]) {
        self.ranges = ranges
    }

    /// `bitRate` when the encoder takes it, otherwise the nearest rate it takes, the lower on a tie.
    func nearest(to bitRate: Int) -> Int {
        var best: (rate: Int, distance: Int)?
        for range in ranges {
            let rate = min(range.upperBound, max(range.lowerBound, bitRate))
            let distance = abs(rate - bitRate)
            if best.map({ distance < $0.distance || (distance == $0.distance && rate < $0.rate) }) ?? true {
                best = (rate, distance)
            }
        }
        return best?.rate ?? bitRate
    }
}
