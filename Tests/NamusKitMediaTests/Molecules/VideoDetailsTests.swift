import AVFoundation
import Foundation
import Testing
@testable import NamusKitMedia

/// What a video's header says is read only within what any media can be.
@Suite("Video details", .timeLimit(.minutes(1)))
struct VideoDetailsTests {
    private static let aYear: Int64 = 365 * 24 * 60 * 60

    /// A header can say a video runs for any time at all. One that runs longer than any media can, a year, is damaged
    /// or crafted, so the video is unreadable.
    @Test func aVideoWhoseHeaderSaysItRunsLongerThanAnyMediaCanIsUnreadable() async throws {
        let directory = try TemporaryDirectory()
        let source = directory.file("long.mp4")
        try await Fixtures.writeVideo(to: source, width: 64, height: 48, frameCount: 10)
        try MovieHeader.claimLength(ofMovieAt: source, seconds: UInt32.max)

        await #expect(throws: MediaError.unreadable) {
            _ = try await VideoDetails(contentsOf: source)
        }
    }

    /// A header's length counts up to a year, as long as any media can run, and no further.
    @Test func aHeadersLengthCountsUpToAYear() throws {
        let year = try VideoTracks.duration(of: CMTime(value: Self.aYear, timescale: 1))
        #expect(year > MediaDescriptor.maximumDuration - .seconds(1))
        let unreadable = [CMTime(value: Self.aYear + 1, timescale: 1), CMTime(value: .max, timescale: 1), .indefinite]
        for time in unreadable {
            #expect(throws: MediaError.unreadable, "\(time.seconds) seconds") {
                _ = try VideoTracks.duration(of: time)
            }
        }
    }
}

/// Rewrites the lengths an MP4's header gives, as a damaged or crafted file might: the movie's, counted in whole
/// seconds, and its tracks' and their edits', in the same units.
private enum MovieHeader {
    /// Makes the MP4 at `url` say it runs for `seconds`.
    static func claimLength(ofMovieAt url: URL, seconds: UInt32) throws {
        var bytes = [UInt8](try Data(contentsOf: url))
        let rewritten = rewrite(&bytes, in: 0..<bytes.count, seconds: UInt64(seconds))
        try #require(rewritten.contains("mvhd"), "The file has no movie header to rewrite")
        try Data(bytes).write(to: url)
    }

    /// Rewrites the lengths in the boxes within `range`, and returns the kinds of box rewritten.
    private static func rewrite(_ bytes: inout [UInt8], in range: Range<Int>, seconds: UInt64) -> [String] {
        var rewritten: [String] = []
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            var size = Int(read(bytes, at: offset, width: 4))
            let kind = String(bytes: bytes[offset + 4..<offset + 8], encoding: .ascii) ?? ""
            var header = 8
            if size == 1 {
                size = Int(read(bytes, at: offset + 8, width: 8))
                header = 16
            } else if size == 0 {
                size = range.upperBound - offset
            }
            guard size >= header, offset + size <= range.upperBound else { break }
            let body = offset + header
            // A box with lengths starts with its version: 1 counts them in 8 bytes, 0 in 4.
            let width = body < offset + size && bytes[body] == 1 ? 8 : 4
            switch kind {
            case "moov", "trak", "edts":
                rewritten += rewrite(&bytes, in: body..<offset + size, seconds: seconds)
            case "mvhd":
                // Version and flags, and the dates it was made and changed, then the time scale and the length.
                let timeScale = body + 4 + 2 * width
                write(1, to: &bytes, at: timeScale, width: 4)
                write(seconds, to: &bytes, at: timeScale + 4, width: width)
                rewritten.append(kind)
            case "tkhd":
                // Version and flags, the dates, the track's number and a reserved word, then the length.
                write(seconds, to: &bytes, at: body + 4 + 2 * width + 8, width: width)
                rewritten.append(kind)
            case "elst":
                // Version and flags and the count of edits, then each edit: its length, where it starts and its rate.
                let count = Int(read(bytes, at: body + 4, width: 4))
                for edit in 0..<count {
                    write(seconds, to: &bytes, at: body + 8 + edit * (2 * width + 4), width: width)
                }
                rewritten.append(kind)
            default:
                break
            }
            offset += size
        }
        return rewritten
    }

    /// The big-endian number of `width` bytes at `offset`.
    private static func read(_ bytes: [UInt8], at offset: Int, width: Int) -> UInt64 {
        bytes[offset..<offset + width].reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// Writes `value` as a big-endian number of `width` bytes at `offset`.
    private static func write(_ value: UInt64, to bytes: inout [UInt8], at offset: Int, width: Int) {
        for index in 0..<width {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> UInt64(8 * (width - 1 - index)))
        }
    }
}
