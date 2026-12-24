import NamusKitUI
import SwiftUI

/// The fields of the test's form.
package enum FormHostField: Hashable, CaseIterable {
    case name, email, phone, notes
}

/// Where a test keeps the proxy the form's bar was given, to save through it as the bar's button would.
@MainActor
package final class KeptFormProxy {
    package var proxy: FormProxy?

    /// A keeper that holds no proxy yet.
    package init() {}

    /// Keeps `proxy`, and returns nothing to draw.
    package func keep(_ proxy: FormProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}

/// A form of three fields, as an app's screen holds one, with the fields `problems` names in error, each named in the
/// app's words, and the app's `save`.
package struct FormHost: View {
    let problems: [FormHostField]
    let kept: KeptFormProxy
    let save: @MainActor () async throws -> Void

    @FocusState private var focus: FormHostField?
    @State private var name = Written.appText

    /// A form with the fields `problems` names in error, whose bar's proxy `kept` keeps, saved by `save`.
    package init(
        problems: [FormHostField],
        kept: KeptFormProxy,
        save: @escaping @MainActor () async throws -> Void = {}
    ) {
        self.problems = problems
        self.kept = kept
        self.save = save
    }

    package var body: some View {
        FormTemplate(
            focus: $focus,
            fields: [.name, .email, .phone],
            problems: problems.map { field in
                FormProblem(
                    field,
                    name: Text(verbatim: Written.appText),
                    ValidationMessage(Written.appText, reason: .missing)
                )
            },
            hasChanges: true
        ) {
            Section {
                TextField(text: $name) { Text(verbatim: Written.appText) }
                    .formField(.name, focus: $focus)
            } header: {
                Text(verbatim: Written.appText)
            }
        } bar: { form in
            kept.keep(form)
        } save: {
            try await save()
        }
    }
}
