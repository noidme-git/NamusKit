@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import NamusKitMedia

@Suite("Voice notes")
struct VoiceNoteTests {
    @Test("The recorder settings make a mono AAC file", arguments: [VoiceNoteSettings.standard, .compact])
    func recorderSettingsWriteMonoAAC(settings: VoiceNoteSettings) throws {
        let directory = try TemporaryDirectory()
        let note = directory.file("note.\(VoiceNoteSettings.fileExtension)")
        try Fixtures.writeSamples(
            to: note,
            settings: settings.recorderSettings,
            frameCount: Int(settings.sampleRate),
            sampleRate: settings.sampleRate,
            sample: Fixtures.tone(amplitude: 0.5, sampleRate: settings.sampleRate)
        )

        let file = try AVAudioFile(forReading: note)
        #expect(file.fileFormat.channelCount == 1)
        #expect(file.fileFormat.sampleRate == settings.sampleRate)
        #expect(file.fileFormat.settings[AVFormatIDKey] as? UInt32 == kAudioFormatMPEG4AAC)
    }

    @Test("The recorder settings name AAC, one channel, the sample rate and the bit rate")
    func recorderSettingsKeys() {
        let settings = VoiceNoteSettings(sampleRate: 22_050, bitRate: 24_000).recorderSettings
        #expect(settings[AVFormatIDKey] as? AudioFormatID == kAudioFormatMPEG4AAC)
        #expect(settings[AVNumberOfChannelsKey] as? Int == 1)
        #expect(settings[AVSampleRateKey] as? Double == 22_050)
        #expect(settings[AVEncoderBitRateKey] as? Int == 24_000)
        #expect(VoiceNoteSettings.mimeType == "audio/mp4")
    }

    @Test("Details give the length and a waveform that rises where the sound starts")
    func detailsOfRecording() async throws {
        let directory = try TemporaryDirectory()
        let note = directory.file("note.wav")
        // A second of silence, then a second of tone.
        let tone = Fixtures.tone(amplitude: 0.5)
        try Fixtures.writeAudio(to: note, frameCount: 32_000) { frame in frame < 16_000 ? 0 : tone(frame) }

        let details = try await VoiceNoteDetails(contentsOf: note, barCount: 10)
        #expect(abs(details.duration.timeInterval - 2) < 0.01)
        #expect(details.waveform.barCount == 10)
        let levels = details.waveform.levels
        #expect(levels.prefix(5).allSatisfy { $0 < 0.01 })
        #expect(levels.suffix(5).allSatisfy { $0 > 0.9 })
        #expect(levels.max() == 1, "the loudest bar is scaled to 1")
        let size = try FileManager.default.attributesOfItem(atPath: note.path)[.size] as? Int
        #expect(details.byteCount == size)
    }

    @Test("A quieter stretch has lower bars")
    func waveformFollowsLoudness() async throws {
        let directory = try TemporaryDirectory()
        let note = directory.file("note.wav")
        let quiet = Fixtures.tone(amplitude: 0.1)
        let loud = Fixtures.tone(amplitude: 0.8)
        try Fixtures.writeAudio(to: note, frameCount: 16_000) { frame in frame < 8000 ? quiet(frame) : loud(frame) }

        let levels = try await VoiceNoteDetails(contentsOf: note, barCount: 2).waveform.levels
        #expect(levels[1] == 1)
        #expect(abs(levels[0] - 0.125) < 0.02, "an eighth of the amplitude, an eighth of the level")
    }

    @Test("A silent recording has a waveform of zeros")
    func silence() async throws {
        let directory = try TemporaryDirectory()
        let note = directory.file("silence.wav")
        try Fixtures.writeAudio(to: note, frameCount: 8000) { _ in 0 }
        let details = try await VoiceNoteDetails(contentsOf: note, barCount: 16)
        #expect(details.waveform.levels == Array(repeating: 0, count: 16))
    }

    @Test("A recording shorter than its bars still fills every bar")
    func fewerFramesThanBars() async throws {
        let directory = try TemporaryDirectory()
        let note = directory.file("short.wav")
        try Fixtures.writeAudio(to: note, frameCount: 10) { frame in frame.isMultiple(of: 2) ? 0.5 : -0.5 }
        let details = try await VoiceNoteDetails(contentsOf: note, barCount: 64)
        #expect(details.waveform.barCount == 64)
        #expect(details.waveform.levels.allSatisfy { $0 == 1 })
    }

    @Test("A file that isn't audio is unreadable, and a missing one can't be accessed")
    func rejectsNonAudio() async throws {
        let directory = try TemporaryDirectory()
        let text = try directory.write(Data("not audio".utf8), to: "note.m4a")
        await #expect(throws: MediaError.unreadable) {
            try await VoiceNoteDetails(contentsOf: text)
        }
        await #expect(throws: MediaError.fileAccessFailed) {
            try await VoiceNoteDetails(contentsOf: directory.file("missing.m4a"))
        }
    }
}

@Suite("Waveforms")
struct WaveformTests {
    @Test("Levels are kept to 256 steps, clamped to 0...1, with anything not a number as silence")
    func quantizes() {
        let waveform = Waveform(levels: [0, 0.5, 1, 1.5, -1, .nan, .infinity])
        #expect(waveform.samples == [0, 128, 255, 255, 0, 0, 0])
        #expect(waveform.levels[2] == 1)
        #expect(Waveform(levels: waveform.levels) == waveform, "levels read back make the same waveform")
    }

    @Test("Resampling to fewer bars keeps each stretch's loudest")
    func resamplesDown() {
        let waveform = Waveform(samples: [10, 200, 30, 40, 250, 60])
        #expect(waveform.resampled(toBarCount: 3).samples == [200, 40, 250])
        #expect(waveform.resampled(toBarCount: 1).samples == [250])
    }

    @Test("Resampling to more bars repeats them")
    func resamplesUp() {
        let waveform = Waveform(samples: [10, 200])
        #expect(waveform.resampled(toBarCount: 4).samples == [10, 10, 200, 200])
        #expect(waveform.resampled(toBarCount: 2) == waveform)
    }

    @Test("An empty waveform resamples to silence")
    func resamplesEmpty() {
        #expect(Waveform(levels: []).resampled(toBarCount: 3).levels == [0, 0, 0])
    }
}
