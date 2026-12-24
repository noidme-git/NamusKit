import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// An address form over the address `address` holds, with its own focus, as a form template holds one.
    private struct AddressFormDrive: View {
        let address: Binding<PostalAddress>
        let fields: [AddressForm<PostalAddress.Part>.Field]
        @FocusState private var focus: PostalAddress.Part?

        var body: some View {
            AddressForm(address: address, fields: fields, focus: $focus)
        }
    }

    /// A review composer over the draft `draft` holds, with its own focus, as a form template holds one.
    private struct ReviewComposerDrive: View {
        let draft: Binding<ReviewDraft>
        let fields: [ReviewComposer<ReviewDraft.Part>.Field]
        @FocusState private var focus: ReviewDraft.Part?

        var body: some View {
            ReviewComposer(draft: draft, fields: fields, focus: $focus)
        }
    }

    /// Draws an ``AddressForm`` whose words, address and calling code's chooser are the app's text, its city in
    /// error, then turns its default on as a person would, and returns what it writes.
    static func driveAddressForm(_ log: Log) -> [Written] {
        let address = HeldValue(PostalAddress(
            id: appText,
            label: appText,
            recipientName: appText,
            phoneNumber: appText,
            lines: [appText],
            city: appText,
            region: appText,
            postalCode: appText,
            instructions: appText
        ))
        let words = Text(verbatim: appText)
        let fields: [AddressForm<PostalAddress.Part>.Field] = [
            .recipientName(words, isRequired: true),
            .phoneNumber(words, code: CallingCode(region: Locale.Region("IN"), number: 91)) {},
            .line(0, words),
            .city(words, error: ValidationMessage(String(appText), reason: .missing)),
            .region(words, options: [appText], prompt: words),
            .postalCode(words),
            .instructions(words),
            .label(words, options: [appText]),
            .isDefault(words)
        ]
        func form() -> some View {
            AddressFormDrive(address: address.binding, fields: fields).frame(width: 360).log(log)
        }
        let stage = Stage(form())
        address.value.isDefault = true
        stage.show(form())
        return [
            Written(.notice, "shown parts=9"),
            Written(.warning, "validationFailed part=city reason=missing"),
            Written(.debug, "edited part=isDefault")
        ]
    }

    /// Draws a ``ReviewComposer`` whose words and draft are the app's text, with no rating yet and its rating in
    /// error, then rates it as a person would, and returns what it writes.
    static func driveReviewComposer(_ log: Log) -> [Written] {
        let draft = HeldValue(ReviewDraft(rating: 0, title: appText, text: appText))
        let words = Text(verbatim: appText)
        let fields: [ReviewComposer<ReviewDraft.Part>.Field] = [
            .rating(
                words,
                labels: [words],
                isRequired: true,
                error: ValidationMessage(String(appText), reason: .missing)
            ),
            .title(words),
            .text(words, help: words),
            .photos(words, maximum: 2, onAdd: {}, onRetry: { _ in })
        ]
        func composer() -> some View {
            ReviewComposerDrive(draft: draft.binding, fields: fields).frame(width: 360).log(log)
        }
        let stage = Stage(composer())
        draft.value.rating = 3
        stage.show(composer())
        return [
            Written(.notice, "shown parts=4"),
            Written(.warning, "validationFailed part=rating reason=missing"),
            Written(.debug, "edited part=rating")
        ]
    }
}
