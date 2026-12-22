import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

struct SettingsSearchTests {
    let world = World()

    /// The sections `query` matches in an index of the registry's sections.
    func matches(_ query: String, in registry: SettingsRegistry) -> [SettingsSection] {
        SearchIndex(sections: registry.sections, locale: world.locale)
            .sections(matching: SearchText.words(of: query, locale: world.locale))
    }

    /// What `query` finds, as each section's ID and its settings' keys.
    func found(_ query: String, in sections: [SettingsSection] = Sample.sections()) -> [String: [SettingKey]] {
        let matches = matches(query, in: world.registry(sections))
        return Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0.settings.map(\.key)) })
    }

    @Test("An empty query, or one of spaces, finds everything", arguments: ["", "   ", "\n\t"])
    func emptyQuery(query: String) {
        let registry = world.registry()
        let matches = matches(query, in: registry)
        #expect(matches.map(\.id) == registry.sections.map(\.id))
        #expect(matches.map(\.settings.count) == registry.sections.map(\.settings.count))
    }

    @Test("A setting is found by part of its title, ignoring case")
    func byTitle() {
        #expect(found("receipts") == ["privacy": [Keys.readReceipts]])
        #expect(found("RECEIPT") == ["privacy": [Keys.readReceipts]])
        #expect(found("ead rec") == ["privacy": [Keys.readReceipts]])
    }

    @Test("A setting is found by its keywords, ignoring accents")
    func byKeyword() {
        #expect(found("seen") == ["privacy": [Keys.readReceipts]])
        #expect(found("cafe") == ["privacy": [Keys.readReceipts]])
        #expect(found("café") == ["privacy": [Keys.readReceipts]])
    }

    @Test("A setting is found however a keyboard typed its words, as a search index finds them")
    func byWhatKeyboardsTypeDifferently() {
        let section = SettingsSection("x", title: "X", settings: [
            .toggle("x.a", title: "हिन्दी", default: true, keywords: ["२०२४"]),
            .toggle("x.b", title: "Beta", default: true)
        ])
        for query in ["हिंदी", "हिन", "हिं", "2024"] {
            #expect(found(query, in: [section]) == ["x": ["x.a"]], "\(query)")
        }
    }

    @Test("A choice is found by its options' titles")
    func byOption() {
        #expect(found("automatic") == ["appearance": [Keys.theme]])
    }

    @Test("A setting is found by its subtitle")
    func bySubtitle() {
        let section = SettingsSection("x", title: "X", settings: [
            .toggle("x.a", title: "Alpha", default: true, subtitle: "Uses more battery"),
            .toggle("x.b", title: "Beta", default: true)
        ])
        #expect(found("battery", in: [section]) == ["x": ["x.a"]])
    }

    @Test("A section whose title or keywords match keeps all its settings")
    func bySection() {
        #expect(found("privacy") == ["privacy": [Keys.readReceipts, Keys.typing]])
        #expect(found("look") == ["appearance": [Keys.theme, Keys.textSize]])
    }

    @Test("Every word must match, each anywhere in the setting's or its section's words")
    func everyWord() {
        #expect(found("privacy typing") == ["privacy": [Keys.typing]])
        #expect(found("typing privacy") == ["privacy": [Keys.typing]])
        #expect(found("show") == ["notifications": [Keys.notificationsOn, Keys.preview]])
        #expect(found("show previews") == ["notifications": [Keys.preview]])
        #expect(found("typing zebra").isEmpty)
    }

    @Test("Settings of every kind are found, across sections, in order")
    func acrossSections() {
        let registry = world.registry()
        let matches = matches("e", in: registry)
        #expect(matches.map(\.id) == registry.sections.map(\.id).filter { matches.map(\.id).contains($0) })
        #expect(found("version") == ["about": [Keys.version]])
        #expect(found("clear cache") == ["about": [Keys.clearCache]])
        #expect(found("help") == ["about": [Keys.help]])
    }

    @Test("A query that matches nothing finds no sections")
    func nothing() {
        #expect(found("zzz").isEmpty)
    }

    @Test("Full-width characters match their usual form")
    func width() {
        #expect(found("ｔｙｐｉｎｇ") == ["privacy": [Keys.typing]])
    }
}
