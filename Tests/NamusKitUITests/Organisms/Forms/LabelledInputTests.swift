import SwiftUI
import Testing
@testable import NamusKitUI

/// An input that isn't typed, laid out as a form field is: its label above it, its help or error under it, the error
/// read out once as it appears and written by its reason, and the input named for VoiceOver by its label, with
/// "required" and the error's words, as a form field is.
@MainActor
struct LabelledInputTests {
    static let missing = ValidationMessage(String("Choose a rating"), reason: .missing)
    static let tooLow = ValidationMessage(String("Rate at least one star"), reason: .tooShort)

    /// A required rating laid out as a form field, with `error`, telling `heard` what it announces.
    static func rating(error: ValidationMessage?, heard: HeardAnnouncements) -> some View {
        LabelledInput(Text(verbatim: "Overall rating"), error: error, isRequired: true) {
            RatingPicker(Text(verbatim: "Overall rating"), selection: .constant(0), maximum: 5)
        }
        .environment(\.announcer, Announcer { heard.announce($0) })
        .environment(\.locale, Locale(identifier: "en"))
        .frame(width: 360)
    }

    @Test("An error that appears is read out once; drawn again with the same error, nothing more is")
    func announcesOnce() {
        let heard = HeardAnnouncements()
        let stage = Stage(Self.rating(error: nil, heard: heard))
        #expect(heard.words.isEmpty)
        stage.show(Self.rating(error: Self.missing, heard: heard))
        #expect(heard.words == ["Choose a rating"])
        stage.show(Self.rating(error: Self.missing, heard: heard))
        #expect(heard.words == ["Choose a rating"], "the same error, already heard")
        stage.show(Self.rating(error: Self.tooLow, heard: heard))
        #expect(heard.words == ["Choose a rating", "Rate at least one star"], "a new reason is read out")
    }

    /// The input read an error out only as its reason changed, so a new message with the last one's reason, as two of
    /// an app's messages of the default reason are, was never heard.
    @Test("A new error with the last one's reason is read out; the same words made again are not")
    func announcesNewWords() {
        let heard = HeardAnnouncements()
        let stage = Stage(Self.rating(error: Self.missing, heard: heard))
        let delivery = ValidationMessage(String("Rate the delivery too"), reason: .missing)
        stage.show(Self.rating(error: delivery, heard: heard))
        #expect(heard.words == ["Rate the delivery too"])
        let remade = ValidationMessage(String("Rate the delivery too"), reason: .missing)
        stage.show(Self.rating(error: remade, heard: heard))
        #expect(heard.words == ["Rate the delivery too"], "the same words, made again, already heard")
    }

    @Test("An input that shows up with an error says nothing of it, as a form field doesn't")
    func quietAsItAppears() {
        let heard = HeardAnnouncements()
        _ = Stage(Self.rating(error: Self.missing, heard: heard))
        #expect(heard.words.isEmpty)
    }

    @Test("An input named by its label reads the label, required, with the error as its hint, as a form field does")
    func namedByInput() {
        let amount = LabelledInput(Text(verbatim: "Your highest bid"), error: Self.tooLow, isRequired: true) {
            TextField(text: .constant("")) {
                Text(verbatim: "Your highest bid")
            }
        }
        let applied = AppliedAccessibilityReading.values(in: amount.frame(width: 360))
        let named = FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Your highest bid"),
            isRequired: true,
            error: Self.tooLow
        )
        #expect(applied.contains(named))
        #expect(AccessibilityWords(named).label == "Your highest bid, required")
        #expect(AccessibilityWords(named).hint == "Rate at least one star")
    }

    @Test("An input read as a group is named by its label, required, with the error as the group's hint")
    func namedAsGroup() {
        let group = LabelledInput(Text(verbatim: "Photos"), error: Self.missing, naming: .asGroup) {
            Text(verbatim: "Photo")
        }
        let applied = AppliedAccessibilityReading.values(in: group.frame(width: 360))
        #expect(applied.contains(LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Photos"),
            isRequired: false,
            error: Self.missing
        )))
    }
    /// The fuels an app's chips offer.
    static let fuels = ["Petrol", "Diesel", "Electric", "Hybrid"].map {
        FilterFacet.Option(id: $0, title: Text(verbatim: $0))
    }

    @Test("An app's chips in the frame read its label, required, with the error as the hint")
    func appChips() {
        let frame = LabelledInput(Text(verbatim: "Fuel"), error: Self.missing, isRequired: true) {
            ChipGroup(Text(verbatim: "Fuel"), options: Self.fuels, selection: .constant("Petrol"))
        }
        let applied = AppliedAccessibilityReading.values(in: frame.frame(width: 360))
        #expect(applied.contains(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Fuel"),
            isRequired: true,
            error: Self.missing
        )))
    }

    /// A fuel choice in the frame, with `error`, writing to `log`.
    static func fuel(error: ValidationMessage?, log: ComponentLog) -> some View {
        LabelledInput(Text(verbatim: "Fuel"), error: error, isRequired: true) {
            ChipGroup(Text(verbatim: "Fuel"), options: Self.fuels, selection: .constant(nil))
        }
        .environment(\.announcer, Announcer { _ in })
        .frame(width: 360)
        .log(log.log)
    }

    @Test("The frame writes an error by its reason and its clearing, never its words")
    func validationWritten() {
        let log = ComponentLog()
        let stage = Stage(Self.fuel(error: nil, log: log))
        stage.show(Self.fuel(error: Self.missing, log: log))
        stage.show(Self.fuel(error: nil, log: log))
        let own = log.sink.entries.filter { $0.category == FormFieldEvents.category }.map(LogCoverageTests.Written.init)
        #expect(own == [
            LogCoverageTests.Written(.warning, "invalid reason=missing"),
            LogCoverageTests.Written(.debug, "valid")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("Choose a rating") })
    }

    @Test("The frame's help shows under the input while there's no error, and gives way to the error")
    func help() throws {
        func helpDrawn(error: ValidationMessage?) throws -> Bool {
            let frame = LabelledInput(
                Text(verbatim: "Available from"),
                help: ComponentDirection.probe(ComponentDirection.red),
                error: error
            ) {
                Text(verbatim: "1 December")
            }
            .frame(width: 360)
            return try ComponentDirection.centre(
                of: ComponentDirection.red,
                in: frame,
                family: .solid,
                direction: .leftToRight
            ) != nil
        }
        #expect(try helpDrawn(error: nil))
        #expect(try !helpDrawn(error: Self.missing))
    }
}

/// What a probe input saw of the labels' visibility, each time it appeared.
@MainActor
final class SeenLabels {
    /// What it saw, first first.
    var visibilities: [Visibility] = []
}

/// An input that notes the labels' visibility its environment gives it.
struct LabelsProbe: View {
    let seen: SeenLabels

    @Environment(\.labelsVisibility) private var visibility

    var body: some View {
        Color.clear
            .frame(width: 10, height: 10)
            .onAppear { seen.visibilities.append(visibility) }
    }
}
