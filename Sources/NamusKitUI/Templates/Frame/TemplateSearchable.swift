import SwiftUI

/// The system's search field over a template, where the template has text for it, and nothing otherwise: the one way
/// a template puts the system's field over its screen, as a settings page's search and a search screen's do, the
/// search screen's only where the app gave no field of the kit's in its place.
struct TemplateSearchable: ViewModifier {
    /// What people type in the field; nil for no field.
    let text: Binding<String>?
    /// The words the empty field shows; nil for the system's own.
    let prompt: Text?

    func body(content: Content) -> some View {
        if let text {
            content.searchable(text: text, prompt: prompt)
        } else {
            content
        }
    }
}
