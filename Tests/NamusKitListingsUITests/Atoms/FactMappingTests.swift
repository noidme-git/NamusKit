import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// A listing's value as a fact: labelled by the attribute's title, each kind written through the kit's formats, a year
/// never grouped.
@MainActor
struct FactMappingTests {
    /// The words `value` shows as `key`'s fact, in English in India; nil for no fact.
    func shown(_ key: ListingAttribute.Key, _ value: AttributeValue?, options: [ListingAttribute.Option]? = nil)
        -> String? {
        guard let fact = Fact(Samples.attribute(key), value: value, options: options, yes: Text("Yes"), no: Text("No")),
              case .shown(let text) = fact.value else { return nil }
        return text.words
    }

    @Test("A fact is labelled by the attribute's title and found by its key")
    func label() throws {
        let fact = try #require(Fact(
            Samples.attribute(Samples.frameSize), value: .number(56), yes: Text("Yes"), no: Text("No")
        ))
        #expect(fact.id == "frame-size")
        #expect(fact.label == Text(verbatim: "Frame size"))
    }

    @Test("Each kind of value is written as its attribute says")
    func kinds() {
        #expect(shown(Samples.serial, .text("WX-1234")) == "WX-1234")
        #expect(shown(Samples.frameSize, .number(56)) == "56 cm")
        #expect(shown(Samples.sensor, .number(48)) == "48 MP")
        #expect(shown(Samples.deposit, .money(150, currencyCode: "EUR")) == "€150")
        #expect(shown(Samples.colours, .choice(["red", "black"])) == "Black, Red")
        #expect(shown(Samples.lights, .flag(true)) == "Yes")
        #expect(shown(Samples.lights, .flag(false)) == "No")
        #expect(shown(Samples.available, .date(DateComponents(year: 2027, month: 3, day: 4))) == "4 Mar 2027")
    }

    @Test("A length and an amount read to VoiceOver in full: the unit's name, and the currency's")
    func spoken() throws {
        let length = NumberFormat.Style(.length(.centimeters, usage: .asProvided))
        let money = NumberFormat.Style(.currency(code: "EUR"))
        #expect(length.spoken.locale(Locale(identifier: "en_US")).format(56) == "56 centimeters")
        #expect(money.spoken.locale(Locale(identifier: "en_US")).format(150) == "150 euros")

        #expect(value(Samples.frameSize, .number(56)) == Text(56, format: length)
            .accessibilityLabel(Text(56, format: length.spoken)))
        #expect(value(Samples.frameSize, .number(56)) != Text(56, format: length))
        #expect(value(Samples.deposit, .money(150, currencyCode: "EUR")) == Text(150, format: money)
            .accessibilityLabel(Text(150, format: money.spoken)))
    }

    /// The text `value` shows as `key`'s fact; nil for no fact.
    func value(_ key: ListingAttribute.Key, _ value: AttributeValue) -> Text? {
        guard let fact = Fact(Samples.attribute(key), value: value, yes: Text("Yes"), no: Text("No")),
              case .shown(let text) = fact.value else { return nil }
        return text
    }

    @Test("A year is written without grouping")
    func year() {
        #expect(shown(Samples.year, .number(2015)) == "2015")
    }

    @Test("A choice whose options load names the options given, and leaves out those it doesn't know")
    func loadedChoice() {
        let options = [ListingAttribute.Option(id: "racer", title: "Racer 2")]
        #expect(shown(Samples.model, .choice(["racer", "gone"]), options: options) == "Racer 2")
        #expect(shown(Samples.model, .choice(["gone"]), options: options) == nil)
        #expect(shown(Samples.model, .choice(["racer"])) == nil)
    }

    @Test("No value, or a value of another kind, has no fact")
    func noFact() {
        #expect(shown(Samples.frameSize, nil) == nil)
        #expect(shown(Samples.frameSize, .text("56")) == nil)
    }
}
