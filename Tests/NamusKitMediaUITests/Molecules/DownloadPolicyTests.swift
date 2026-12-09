import Foundation
import NamusKitMedia
import Testing
@testable import NamusKitMediaUI

@Suite("Which media downloads by itself")
struct DownloadPolicyTests {
    let photo = makeItem("photo")
    let video = makeItem("video", kind: .video)
    let voice = makeItem("voice", kind: .voiceNote)
    let document = makeItem("document", kind: MediaKind(rawValue: 128))

    @Test("The standard policy: photos and voice notes on any network, videos and other kinds on unmetered ones")
    func standard() {
        let policy = DownloadPolicy.standard
        for item in [photo, voice] {
            #expect(policy.allowsAutomaticDownload(of: item, over: .unmetered))
            #expect(policy.allowsAutomaticDownload(of: item, over: .metered))
        }
        for item in [video, document] {
            #expect(policy.allowsAutomaticDownload(of: item, over: .unmetered))
            #expect(policy.decision(for: item, over: .metered) == .wait(.meteredNetwork))
        }
    }

    @Test("Nothing downloads by itself in Low Data Mode", arguments: DownloadPolicy.Rule.allCases)
    func constrained(rule: DownloadPolicy.Rule) {
        let policy = DownloadPolicy(photos: rule, videos: rule, voiceNotes: rule, otherKinds: rule)
        for item in [photo, video, voice, document] {
            #expect(policy.allowsAutomaticDownload(of: item, over: .constrained) == false)
        }
    }

    @Test("The manual policy waits for the person on every network", arguments: NetworkCost.allCases)
    func manual(network: NetworkCost) {
        for item in [photo, video, voice, document] {
            #expect(DownloadPolicy.manual.allowsAutomaticDownload(of: item, over: network) == false)
        }
        #expect(DownloadPolicy.manual.decision(for: photo, over: .unmetered) == .wait(.ruleIsNever))
    }

    @Test("Each kind follows its own rule")
    func kinds() {
        let policy = DownloadPolicy(photos: .never, videos: .always, voiceNotes: .whenUnmetered, otherKinds: .always)
        #expect(policy.allowsAutomaticDownload(of: photo, over: .unmetered) == false)
        #expect(policy.allowsAutomaticDownload(of: video, over: .metered))
        #expect(policy.allowsAutomaticDownload(of: voice, over: .metered) == false)
        #expect(policy.allowsAutomaticDownload(of: voice, over: .unmetered))
        #expect(policy.allowsAutomaticDownload(of: document, over: .metered))
    }

    @Test("Above the size limit, and with a limit but no known size, an item waits")
    func sizeLimit() {
        let policy = DownloadPolicy(maximumByteCount: 1_000)
        #expect(policy.allowsAutomaticDownload(of: makeItem("at", byteCount: 1_000), over: .unmetered))
        #expect(policy.decision(for: makeItem("over", byteCount: 1_001), over: .unmetered) == .wait(.overSizeLimit))
        #expect(policy.decision(for: makeItem("unknown", byteCount: nil), over: .unmetered) == .wait(.unknownSize))
        #expect(policy.decision(for: makeItem("negative", byteCount: -1), over: .unmetered) == .wait(.unknownSize))
    }

    @Test("A limit of zero or less, as a stored setting may hold, lets nothing download by itself", arguments: [0, -1])
    func zeroLimit(limit: Int) {
        var policy = DownloadPolicy.standard
        policy.maximumByteCount = limit
        for byteCount in [0, 1, nil] as [Int?] {
            let item = makeItem("item", byteCount: byteCount)
            #expect(policy.decision(for: item, over: .unmetered) == .wait(.overSizeLimit))
        }
        #expect(DownloadPolicy(maximumByteCount: limit).allowsAutomaticDownload(of: photo, over: .unmetered) == false)
    }

    @Test("Without a limit, an item of any size or none downloads")
    func noLimit() {
        #expect(DownloadPolicy.standard.allowsAutomaticDownload(of: makeItem("huge", byteCount: .max), over: .metered))
        let unknown = makeItem("unknown", byteCount: nil)
        #expect(DownloadPolicy.standard.allowsAutomaticDownload(of: unknown, over: .metered))
    }

    @Test("An item on the device needs no download, and a concealed one never downloads by itself")
    func onDeviceAndConcealed() {
        let policy = DownloadPolicy(photos: .always)
        #expect(policy.decision(for: makeItem("here", isOnDevice: true), over: .unmetered) == .wait(.onDevice))
        #expect(policy.decision(for: makeItem("hidden", isConcealed: true), over: .unmetered) == .wait(.concealed))
    }

    @Test("The rule for a kind an app added is the one for other kinds")
    func ruleForKind() {
        let policy = DownloadPolicy(photos: .always, videos: .never, voiceNotes: .whenUnmetered, otherKinds: .never)
        #expect(policy.rule(for: .photo) == .always)
        #expect(policy.rule(for: .video) == .never)
        #expect(policy.rule(for: .voiceNote) == .whenUnmetered)
        #expect(policy.rule(for: MediaKind(rawValue: 200)) == .never)
    }

    @Test("A policy survives being stored and read back, its rules stored by stable names")
    func coding() throws {
        let policy = DownloadPolicy(
            photos: .whenUnmetered,
            videos: .never,
            voiceNotes: .always,
            otherKinds: .never,
            maximumByteCount: 16_000_000
        )
        let decoder = JSONDecoder()
        for stored in [policy, .standard, .manual] {
            #expect(try decoder.decode(DownloadPolicy.self, from: JSONEncoder().encode(stored)) == stored)
        }
        #expect(DownloadPolicy.Rule.allCases.map(\.rawValue) == ["always", "whenUnmetered", "never"])

        let noLimit = #"{"photos":"always","videos":"never","voiceNotes":"always","otherKinds":"never"}"#
        let read = try decoder.decode(DownloadPolicy.self, from: Data(noLimit.utf8))
        #expect(read == DownloadPolicy(photos: .always, videos: .never, voiceNotes: .always, otherKinds: .never))

        let zeroLimit = #"{"photos":"always","videos":"always","voiceNotes":"always","otherKinds":"always","#
            + #""maximumByteCount":0}"#
        let zero = try decoder.decode(DownloadPolicy.self, from: Data(zeroLimit.utf8))
        #expect(zero.maximumByteCount == 0)
        #expect(zero.allowsAutomaticDownload(of: photo, over: .unmetered) == false)
    }

    @Test("Each reason has a name of its own for logs")
    func reasonNames() {
        let reasons: [DownloadPolicy.Reason] = [
            .onDevice, .concealed, .ruleIsNever, .constrainedNetwork, .meteredNetwork, .overSizeLimit, .unknownSize
        ]
        #expect(Set(reasons.map(\.logName)).count == reasons.count)
    }
}
