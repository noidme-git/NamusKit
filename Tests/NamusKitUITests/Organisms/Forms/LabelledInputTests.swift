import SwiftUI
import Testing
@testable import NamusKitUI

/// An input a form organism lays out as a form field is: its label above it, its error under it, read out once as it
/// appears, and named for VoiceOver by its label, with "required" and the error's words, as a form field is.
@MainActor
struct LabelledInputTests {
    static let missing = ValidationMessage(String("Choose a rating"), reason: .missing)
    static let tooLow = ValidationMessage(String("Rate at least one star"), reason: .tooShort)

    /// A required rating laid out as a form field, with `error`, telling `heard` what it announces.
    static func rating(error: ValidationMessage?, heard: HeardAnnouncements) -> some View {
        LabelledInput(label: Text(verbatim: "Overall rating"), isRequired: true, error: error, naming: .byInput) {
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
        let amount = LabelledInput(
            label: Text(verbatim: "Your highest bid"),
            isRequired: true,
            error: Self.tooLow,
            naming: .byInput
        ) {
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
        let group = LabelledInput(
            label: Text(verbatim: "Photos"),
            isRequired: false,
            error: Self.missing,
            naming: .asGroup
        ) {
            Text(verbatim: "Photo")
        }
        let applied = AppliedAccessibilityReading.values(in: group.frame(width: 360))
        #expect(applied.contains(LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Photos"),
            isRequired: false,
            error: Self.missing
        )))
    }
}
