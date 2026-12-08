@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import NamusKitMedia

/// A directory of its own under the system's temporary directory, removed when the value goes.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "media-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// A path in the directory named `name`, with nothing there yet.
    func file(_ name: String) -> URL {
        url.appending(path: name)
    }

    /// A file named `name` holding `data`.
    func write(_ data: Data, to name: String) throws -> URL {
        let file = file(name)
        try data.write(to: file)
        return file
    }
}

/// Generated media: images, audio and video made in the test, so nothing is read from the network or the bundle.
enum Fixtures {
    // MARK: Images

    /// A picture of `width` by `height`: a gradient under deterministic noise, which compresses about as badly as a
    /// photo does.
    static func image(width: Int, height: Int, seed: UInt32 = 1) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var state = seed
        for row in 0..<height {
            for column in 0..<width {
                state = state &* 1_664_525 &+ 1_013_904_223
                let noise = UInt8(truncatingIfNeeded: state >> 24) / 3
                let offset = (row * width + column) * 4
                pixels[offset] = UInt8(column * 170 / max(1, width - 1)) &+ noise
                pixels[offset + 1] = UInt8(row * 170 / max(1, height - 1)) &+ noise
                pixels[offset + 2] = 120 &+ noise
                pixels[offset + 3] = 255
            }
        }
        return context.makeImage()!
    }

    /// The metadata a phone's camera writes: where, with what, and when.
    nonisolated(unsafe) static let cameraMetadata: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 12.97,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 77.59,
            kCGImagePropertyGPSLongitudeRef: "E"
        ] as [CFString: Any],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake: "ExampleCamera",
            kCGImagePropertyTIFFModel: "Model 1"
        ] as [CFString: Any],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05",
            kCGImagePropertyExifLensModel: "Example Lens"
        ] as [CFString: Any],
        kCGImagePropertyIPTCDictionary: [
            kCGImagePropertyIPTCCity: "Example City",
            kCGImagePropertyIPTCCaptionAbstract: "A caption"
        ] as [CFString: Any]
    ]

    /// An image file of `width` by `height` in `type`, with `properties` as its metadata.
    static func encoded(
        width: Int,
        height: Int,
        type: UTType = .jpeg,
        properties: [CFString: Any] = [:],
        seed: UInt32 = 1
    ) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = 0.9
        let picture = image(width: width, height: height, seed: seed)
        CGImageDestinationAddImage(destination, picture, options as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// The metadata of the image in `data`.
    static func properties(of data: Data) -> [CFString: Any] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    /// The stored width and height of the image in `data`, as its header says.
    static func storedSize(of data: Data) -> PixelSize {
        let properties = properties(of: data)
        return PixelSize(
            width: (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0,
            height: (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        )
    }

    /// A JPEG of `width` by `height` without a colour profile, as small in bytes as a placeholder's.
    static func smallJPEG(width: Int, height: Int) throws -> Data {
        try Placeholder.encode(image(width: width, height: height), quality: 0.5)
    }

    // MARK: Audio

    /// A mono 16-bit PCM WAV file at `url`, `frameCount` frames long at `sampleRate`, each frame's sample given by
    /// `sample` from -1 to 1.
    static func writeAudio(
        to url: URL,
        frameCount: Int,
        sampleRate: Double = 16_000,
        sample: (Int) -> Float
    ) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        try writeSamples(to: url, settings: settings, frameCount: frameCount, sampleRate: sampleRate, sample: sample)
    }

    /// An audio file at `url` written with `settings`, `frameCount` frames long, from float samples.
    static func writeSamples(
        to url: URL,
        settings: [String: Any],
        frameCount: Int,
        sampleRate: Double,
        sample: (Int) -> Float
    ) throws {
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false
        )
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let block = 4096
        var written = 0
        while written < frameCount {
            let count = min(block, frameCount - written)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            let channel = buffer.floatChannelData![0]
            for offset in 0..<count {
                channel[offset] = sample(written + offset)
            }
            try file.write(from: buffer)
            written += count
        }
    }

    /// A sine wave of `amplitude` at 440 Hz, sampled at `sampleRate`.
    static func tone(amplitude: Float, sampleRate: Double = 16_000) -> (Int) -> Float {
        { frame in amplitude * Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate)) }
    }

    // MARK: Video

    /// An H.264 MP4 at `url` of `width` by `height` pixels, `frameCount` frames at 30 a second, turned by
    /// `transform` as it plays.
    static func writeVideo(
        to url: URL,
        width: Int,
        height: Int,
        frameCount: Int = 30,
        transform: CGAffineTransform = .identity
    ) async throws {
        try await SampleVideoWriter(
            url: url, width: width, height: height, frameCount: frameCount, transform: transform
        ).write()
    }

    /// An MP4 at `url` with the picture of the video at `video` and the sound of the audio file at `audio`.
    static func combine(video: URL, audio: URL, to url: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        let duration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first!
        let sourceAudio = try await audioAsset.loadTracks(withMediaType: .audio).first!
        let anyTrack = kCMPersistentTrackID_Invalid
        let picture = composition.addMutableTrack(withMediaType: .video, preferredTrackID: anyTrack)!
        try picture.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceVideo, at: .zero)
        let sound = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: anyTrack)!
        try sound.insertTimeRange(
            CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, audioDuration)), of: sourceAudio, at: .zero
        )
        let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)!
        try await export.export(to: url, as: .mp4)
    }
}

/// Writes a short generated video: a gradient whose blue changes from frame to frame.
private final class SampleVideoWriter: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width: Int
    private let height: Int
    private let frameCount: Int
    private var frame = 0

    init(url: URL, width: Int, height: Int, frameCount: Int, transform: CGAffineTransform) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        input.transform = transform
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        self.width = width
        self.height = height
        self.frameCount = frameCount
    }

    func write() async throws {
        precondition(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "test.video.writer")) { [self] in
                while input.isReadyForMoreMediaData {
                    let shade = UInt8(frame * 255 / max(1, frameCount))
                    guard frame < frameCount, let buffer = makeBuffer(shade: shade) else {
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                    adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
                    frame += 1
                }
            }
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? MediaError.encodingFailed }
    }

    private func makeBuffer(shade: UInt8) -> CVPixelBuffer? {
        guard let pool = adaptor.pixelBufferPool else { return nil }
        var created: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
        guard let buffer = created else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let base = CVPixelBufferGetBaseAddress(buffer)!.bindMemory(to: UInt8.self, capacity: rowBytes * height)
        for row in 0..<height {
            for column in 0..<width {
                let offset = row * rowBytes + column * 4
                base[offset] = shade
                base[offset + 1] = UInt8(column * 255 / max(1, width - 1))
                base[offset + 2] = UInt8(row * 255 / max(1, height - 1))
                base[offset + 3] = 255
            }
        }
        return buffer
    }
}
