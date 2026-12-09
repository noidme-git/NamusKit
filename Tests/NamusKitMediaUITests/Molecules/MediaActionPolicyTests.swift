import Testing
@testable import NamusKitMediaUI

@Suite("Which actions an item allows")
struct MediaActionPolicyTests {
    let all = MediaActionPolicy(enabled: Set(MediaAction.allCases))

    func refusal(
        _ action: MediaAction,
        _ item: MediaItem,
        policy: MediaActionPolicy? = nil,
        download: DownloadRecord.Phase? = nil,
        running: Set<MediaAction> = []
    ) -> MediaActionPolicy.Refusal? {
        let record = download.map { DownloadRecord(phase: $0, run: 1, isAutomatic: false) }
        return (policy ?? all).refusal(of: action, for: item, download: record, running: running)
    }

    @Test("An item on the device can be saved, shared and removed, but not downloaded")
    func onDevice() {
        let item = makeItem("here", isOnDevice: true)
        #expect(refusal(.download, item) == .onDevice)
        #expect(refusal(.save, item) == nil)
        #expect(refusal(.share, item) == nil)
        #expect(refusal(.remove, item) == nil)
    }

    @Test("An item off the device can be downloaded and removed; saving and sharing wait for its file")
    func offDevice() {
        let item = makeItem("there")
        #expect(refusal(.download, item) == nil)
        #expect(refusal(.save, item) == .notOnDevice)
        #expect(refusal(.share, item) == .notOnDevice)
        #expect(refusal(.remove, item) == nil)
    }

    @Test("An item that doesn't allow export can't be saved or shared, but downloads and can be removed")
    func exportRestricted() {
        let here = makeItem("here", isOnDevice: true, allowsExport: false)
        #expect(refusal(.save, here) == .exportRestricted)
        #expect(refusal(.share, here) == .exportRestricted)
        #expect(refusal(.remove, here) == nil)
        #expect(refusal(.download, makeItem("there", allowsExport: false)) == nil)
    }

    @Test("A concealed item offers nothing but removing it from this device")
    func concealed() {
        let item = makeItem("hidden", isOnDevice: true, isConcealed: true)
        #expect(refusal(.download, makeItem("hidden", isConcealed: true)) == .concealed)
        #expect(refusal(.save, item) == .concealed)
        #expect(refusal(.share, item) == .concealed)
        #expect(refusal(.remove, item) == nil)
    }

    @Test("An action the app didn't turn on is never offered")
    func turnedOff() {
        let viewOnly = MediaActionPolicy(enabled: [.download])
        let item = makeItem("here", isOnDevice: true)
        #expect(refusal(.save, item, policy: viewOnly) == .turnedOff)
        #expect(refusal(.share, item, policy: viewOnly) == .turnedOff)
        #expect(refusal(.remove, item, policy: viewOnly) == .turnedOff)
        #expect(refusal(.download, makeItem("there"), policy: viewOnly) == nil)
        #expect(refusal(.download, makeItem("there"), policy: MediaActionPolicy(enabled: [])) == .turnedOff)
    }

    @Test("An action under way isn't offered again; a download under way neither, but a finished one can start again")
    func running() {
        let here = makeItem("here", isOnDevice: true)
        #expect(refusal(.save, here, running: [.save]) == .running)
        #expect(refusal(.share, here, running: [.save]) == nil)
        let there = makeItem("there")
        #expect(refusal(.download, there, download: .waiting) == .running)
        #expect(refusal(.download, there, download: .transferring(progress: 0.5)) == .running)
        #expect(refusal(.download, there, download: .failed) == nil)
        #expect(refusal(.download, there, download: .cancelled) == nil)
    }

    @Test("An item being removed takes nothing more")
    func removing() {
        let here = makeItem("here", isOnDevice: true)
        for action in MediaAction.allCases {
            #expect(refusal(action, here, running: [.remove]) == .running)
        }
    }

    @Test("Each refusal has a name of its own for logs")
    func names() {
        let refusals: [MediaActionPolicy.Refusal] = [
            .turnedOff, .concealed, .exportRestricted, .notOnDevice, .onDevice, .running
        ]
        #expect(Set(refusals.map(\.logName)).count == refusals.count)
        #expect(Set(MediaAction.allCases.map(\.logName)).count == MediaAction.allCases.count)
    }
}
