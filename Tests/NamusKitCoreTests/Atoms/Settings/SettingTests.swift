import Foundation
import NamusKitCore
import Testing

/// A setting of each kind, as its factory makes it: what it holds until the person changes it, and what it keeps.
struct SettingTests {
    static let toggle = Setting.toggle("a.toggle", title: "Toggle", default: false)
    static let choice = Setting.choice("a.choice", title: "Choice", options: [
        SettingOption("one", title: "One"), SettingOption("two", title: "Two")
    ], default: "one")
    static let number = Setting.number("a.number", title: "Number", in: 0...1, step: 0.1, default: 0.3)
    static let text = Setting.text("a.text", title: "Text", default: "hi", maximumLength: 5, allowsEmpty: false)
    static let link = Setting.link("a.link", title: "Link", url: URL(string: "https://example.com")!)
    static let action = Setting.action("a.action", title: "Action") {}
    static let info = Setting.info("a.info", title: "Info", value: "1.0")

    @Test("Settings that hold a value have their default as one; links, actions and info have none")
    func defaults() {
        #expect(Self.toggle.defaultValue == .bool(false))
        #expect(Self.choice.defaultValue == .text("one"))
        #expect(Self.number.defaultValue == .number(0.3))
        #expect(Self.text.defaultValue == .text("hi"))
        #expect(Self.link.defaultValue == nil)
        #expect(Self.action.defaultValue == nil)
        #expect(Self.info.defaultValue == nil)
        let holding = [Self.toggle, Self.choice, Self.number, Self.text].map(\.holdsValue)
        let holdingNone = [Self.link, Self.action, Self.info].map(\.holdsValue)
        #expect(holding == [true, true, true, true])
        #expect(holdingNone == [false, false, false])
    }

    @Test("A setting's ID is its key, and the factories keep what they're given")
    func factories() {
        let setting = Setting.toggle(
            "p.x", title: "X", default: true, subtitle: "More", systemImage: "star", keywords: ["k"],
            shownWhen: .isOn("p.y"), isPrivate: true
        )
        #expect(setting.id == "p.x")
        #expect(setting.systemImage == "star")
        #expect(setting.keywords.count == 1)
        #expect(setting.subtitle != nil)
        #expect(setting.shownWhen == .isOn("p.y"))
        #expect(setting.isPrivate)
        #expect(Self.link.isPrivate == false)
        if case .action(let role, _) = Self.action.kind {
            #expect(role == .standard)
        } else {
            Issue.record("Not an action")
        }
    }
}
