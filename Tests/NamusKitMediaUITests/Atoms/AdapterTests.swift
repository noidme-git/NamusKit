import Foundation
import NamusKitMedia
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitMediaUI

@Suite("Adapters to NamusKitUI's values")
struct AdapterTests {
    // MARK: ContentKind

    @Test("A photo, video or voice note is its kind, with its length")
    func contentKinds() {
        #expect(ContentKind(makeItem("photo")) == .photo)
        #expect(ContentKind(makeItem("video", kind: .video, duration: .seconds(42))) == .video(.seconds(42)))
        #expect(ContentKind(makeItem("video", kind: .video)) == .video(nil))
        #expect(ContentKind(makeItem("voice", kind: .voiceNote, duration: .seconds(7))) == .voice(.seconds(7)))
    }

    @Test("A kind an app added has no kind of the kit's")
    func appKind() {
        #expect(ContentKind(makeItem("document", kind: MediaKind(rawValue: 128))) == nil)
    }

    // MARK: ImageReference

    @Test("A photo's or video's picture loads by the item's identifier, with the kit's label")
    func imageReference() throws {
        let photo = try #require(ImageReference(makeItem("photo")))
        #expect(photo.id == "zebra-photo")
        #expect(photo.accessibilityLabel != nil)

        let video = try #require(ImageReference(makeItem("video", kind: .video)))
        #expect(video.id == "zebra-video")
        #expect(video.accessibilityLabel != nil)
    }

    @Test("The app's own label takes the kit's place")
    func imageReferenceLabel() throws {
        let label = Text(verbatim: "Sunset at the beach")
        let reference = try #require(ImageReference(makeItem("photo"), accessibilityLabel: label))
        #expect(reference.accessibilityLabel == label)
    }

    @Test("A concealed item, a voice note and an app's kind have no picture to load")
    func noImageReference() {
        #expect(ImageReference(makeItem("hidden", isConcealed: true)) == nil)
        #expect(ImageReference(makeItem("hidden", isConcealed: true), accessibilityLabel: Text(verbatim: "A")) == nil)
        #expect(ImageReference(makeItem("voice", kind: .voiceNote)) == nil)
        #expect(ImageReference(makeItem("document", kind: MediaKind(rawValue: 128))) == nil)
    }

    @Test("The kit labels photos and videos, and nothing else")
    func accessibilityLabels() {
        #expect(Words.accessibilityLabel(for: makeItem("photo")) != nil)
        #expect(Words.accessibilityLabel(for: makeItem("video", kind: .video)) != nil)
        #expect(Words.accessibilityLabel(for: makeItem("voice", kind: .voiceNote)) == nil)
        let photo = Words.accessibilityLabel(for: makeItem("photo"))
        #expect(photo != Words.accessibilityLabel(for: makeItem("video", kind: .video)))
    }

    // MARK: TransferState

    @Test("An item on the device is complete; one off it hasn't started, with its size")
    func transferStateOfItem() {
        #expect(TransferState(makeItem("here", isOnDevice: true)) == .complete)
        #expect(TransferState(makeItem("there", byteCount: 2_048)) == .notStarted(byteCount: 2_048))
        #expect(TransferState(makeItem("unknown", byteCount: nil)) == .notStarted(byteCount: nil))
        #expect(TransferState(makeItem("hidden", byteCount: 10, isConcealed: true)) == .notStarted(byteCount: 10))
    }

    @Test("A download shows where it is, until the item is on the device")
    func transferStateOfDownload() {
        let item = makeItem("there")
        func record(_ phase: DownloadRecord.Phase) -> DownloadRecord {
            DownloadRecord(phase: phase, run: 1, isAutomatic: false)
        }

        #expect(TransferState(item, download: record(.waiting)) == .waiting)
        #expect(TransferState(item, download: record(.transferring(progress: 0.25))) == .transferring(progress: 0.25))
        #expect(TransferState(item, download: record(.failed)) == .failed)
        #expect(TransferState(item, download: record(.cancelled)) == .cancelled)
        #expect(TransferState(item, download: record(.complete)) == .complete)
        #expect(TransferState(makeItem("here", isOnDevice: true), download: record(.failed)) == .complete)
    }

    // MARK: ImagePlaceholder.Reason

    @Test("A concealed item's picture is hidden, a failed download's has failed, and any other's is empty")
    func placeholderReason() {
        let item = makeItem("photo")
        let hidden = makeItem("hidden", isConcealed: true)

        #expect(ImagePlaceholder.Reason(hidden, transferState: .failed) == .concealed)
        #expect(ImagePlaceholder.Reason(hidden, transferState: .complete) == .concealed)
        #expect(ImagePlaceholder.Reason(item, transferState: .failed) == .failed)
        #expect(ImagePlaceholder.Reason(item, transferState: .transferring(progress: 0.5)) == .empty)
        #expect(ImagePlaceholder.Reason(item, transferState: .notStarted(byteCount: nil)) == .empty)
        #expect(ImagePlaceholder.Reason(item, transferState: .cancelled) == .empty)
        #expect(ImagePlaceholder.Reason(item, transferState: .complete) == .empty)
    }
}
