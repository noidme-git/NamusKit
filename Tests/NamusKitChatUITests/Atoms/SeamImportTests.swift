import Foundation
import Testing

/// ChatUI runs on the app's own identifiers, so no file of it imports a domain kit: Messaging, Identity, Contacts or
/// Groups. The two adapters NamusKitChatsUI still reads are the only exceptions, until they leave ChatUI.
struct SeamImportTests {
    /// The files that may import a domain kit: NamusKitMessaging's adapters, which NamusKitChatsUI reads.
    static let adapters: Set<String> = [
        "Atoms/ContentKind+Messaging.swift",
        "Atoms/DeliveryStatus+Messaging.swift"
    ]

    @Test("Only the adapter files import a domain kit")
    func onlyAdapterFilesImportDomainKits() throws {
        let folder = PublicTypes.root.appending(path: "Sources").appending(path: "NamusKitChatUI")
        let domainImport = /^import (?:NamusKitMessaging|NamusKitIdentity|NamusKitContacts|NamusKitGroups)$/
            .anchorsMatchLineEndings()
        var importers: Set<String> = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
        where path.hasSuffix(".swift") {
            let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
            if text.firstMatch(of: domainImport) != nil {
                importers.insert(path)
            }
        }
        #expect(importers == Self.adapters)
    }
}
