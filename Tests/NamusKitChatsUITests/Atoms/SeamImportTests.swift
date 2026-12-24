import Foundation
import Testing

/// ChatsUI runs on the app's own identifiers, so neither the kit nor its tests import a kit that brings a backend:
/// Messaging, Identity, Contacts or Groups, or NamusKitTesting, which builds Identity and Nostr for its seed keys; the
/// tests wait on NamusKitCoreTesting's clocks instead. An app puts its own backend behind `InboxService`,
/// `InboxDirectory` and `MessageSearch`; the adapters for NamusKitMessaging live in a wiring kit of their own.
/// NamusKitCore's `KitImportsTests` holds the Package lines to these imports, so neither line lists one either.
struct SeamImportTests {
    @Test("No file of the kit or its tests imports a kit that brings a backend", arguments: [
        ("Sources", "NamusKitChatsUI"),
        ("Tests", "NamusKitChatsUITests")
    ])
    func onlyAdapterFilesImportDomainKits(folder: String, target: String) throws {
        let root = PublicTypes.root.appending(path: folder).appending(path: target)
        let backendImport = /^import NamusKit(?:Messaging|Identity|Contacts|Groups|Testing)$/.anchorsMatchLineEndings()
        var importers: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path(percentEncoded: false))
        where path.hasSuffix(".swift") || path.hasSuffix(".md") {
            let text = try String(contentsOf: root.appending(path: path), encoding: .utf8)
            if text.firstMatch(of: backendImport) != nil {
                importers.append(path)
            }
        }
        #expect(importers.sorted() == [])
    }
}
