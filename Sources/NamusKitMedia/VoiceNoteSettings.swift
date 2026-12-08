@preconcurrency import AVFoundation

/// How a voice note is recorded: mono AAC in an M4A file, at a sample rate and bit rate.
///
/// Pass ``recorderSettings`` to `AVAudioRecorder`, or to `AVAudioFile` when writing samples yourself:
///
/// ```swift
/// let url = drafts.appending(path: "note.\(VoiceNoteSettings.fileExtension)")
/// let recorder = try AVAudioRecorder(url: url, settings: VoiceNoteSettings.standard.recorderSettings)
/// recorder.record()
/// ```
public struct VoiceNoteSettings: Sendable, Hashable {
    /// The file extension voice notes are recorded under: "m4a".
    public static let fileExtension = "m4a"
    /// The MIME type of a recorded voice note: "audio/mp4".
    public static let mimeType = "audio/mp4"

    /// Samples per second. AAC takes 8, 11.025, 12, 16, 22.05, 24, 32, 44.1 and 48 kHz.
    public var sampleRate: Double
    /// The encoded bit rate, in bits per second.
    public var bitRate: Int

    /// Settings of `sampleRate` samples per second at `bitRate` bits per second.
    ///
    /// - Precondition: Both are larger than zero.
    public init(sampleRate: Double, bitRate: Int) {
        precondition(sampleRate > 0 && bitRate > 0, "A sample rate and bit rate must be larger than zero")
        self.sampleRate = sampleRate
        self.bitRate = bitRate
    }

    /// 24 kHz at 32 kbps: clear speech, about 240 KB a minute.
    public static let standard = VoiceNoteSettings(sampleRate: 24_000, bitRate: 32_000)
    /// 16 kHz at 16 kbps: still easy to understand, about 120 KB a minute, for slow or metered networks.
    public static let compact = VoiceNoteSettings(sampleRate: 16_000, bitRate: 16_000)

    /// The settings as `AVAudioRecorder` and `AVAudioFile` take them: AAC, one channel, at this sample rate and bit
    /// rate, encoded at high quality.
    public var recorderSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
    }
}
