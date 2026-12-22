import SwiftUI
import Testing
@testable import NamusKitUI

/// The form and common organisms, with their words in Hindi, Tamil and Telugu, at the default text size and the
/// largest, on a narrow phone: the words show whole, wrapped rather than cut short, and nothing is drawn outside the
/// view.
extension ScriptRenderingOrganismTests {
    @Test(
        "A form field's label, above its input with help and a counter, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func formField(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            FormField(label, text: .constant(""), help: Text(verbatim: sample.label), limit: 50, isRequired: true)
        }
        try ComponentScripts.expectInside(
            FormField(
                Text(verbatim: sample.label),
                text: .constant(sample.name),
                error: ValidationMessage(sample.title, reason: .format),
                limit: 50
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A menu field's label, and the choice or placeholder in its field, show whole, with its error, inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func formFieldMenu(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let options = [FilterFacet.Option(id: "chosen", title: Text(verbatim: sample.title))]
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            FormField(label, selection: .constant(nil), options: options, placeholder: Text(verbatim: sample.label))
        }
        try ComponentScripts.expectInside(
            FormField(
                Text(verbatim: sample.label),
                selection: .constant("chosen"),
                options: options,
                placeholder: Text(verbatim: sample.label),
                error: ValidationMessage(sample.name, reason: .missing),
                isRequired: true
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A value field's label, and its digits beside the currency's symbol, show whole, with its error, inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func formFieldValue(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            FormField(
                label,
                value: .constant(2_225_000),
                format: .currency(code: "INR"),
                help: Text(verbatim: sample.label)
            )
        }
        try ComponentScripts.expectInside(
            FormField(
                Text(verbatim: sample.label),
                value: .constant(2_225_000),
                format: .currency(code: "INR"),
                error: ValidationMessage(sample.name, reason: .tooShort),
                isRequired: true
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A feature row's title, beside its icon or under it at large sizes, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func featureRow(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            FeatureRow(title, detail: Text(verbatim: sample.label), systemImage: "lock.fill")
        }
    }

    @Test(
        "Gated content's message and way forward draw inside it, in every state",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func gatedContent(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for state in GateState.allCases {
            try ComponentScripts.expectInside(
                GatedContent(
                    state: state,
                    reason: .request,
                    message: Text(verbatim: sample.title),
                    actionTitle: Text(verbatim: sample.label),
                    action: {},
                    content: { Text(verbatim: sample.name).textRole(.body) }
                ),
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
    }
}
