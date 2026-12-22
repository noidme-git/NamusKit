#if os(macOS)
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's focus for a search field.
extension SearchFieldTests {
    /// A screen that puts the keyboard in its search field as it appears, through its own focus.
    struct Searching: View {
        let log: Log
        @FocusState private var isSearching: Bool

        var body: some View {
            SearchField(String("Search brands"), text: .constant(""), isFocused: $isSearching)
                .log(log)
                .onAppear {
                    isSearching = true
                }
        }
    }

    /// A screen that puts the keyboard in its search field, which has a camera of the app's, through its own focus.
    struct SearchingWithCamera: View {
        let log: Log
        @FocusState private var isSearching: Bool

        var body: some View {
            SearchField(String("Search products"), text: .constant(""), isFocused: $isSearching, accessories: [
                SearchField.Accessory(String("Camera"), systemImage: "camera") {}
            ])
            .log(log)
            .onAppear {
                isSearching = true
            }
        }
    }

    /// A screen that puts the keyboard in its search field, whose prompts take turns, through its own focus.
    struct SearchingWithPrompts: View {
        let log: Log
        @FocusState private var isSearching: Bool

        var body: some View {
            SearchField(
                text: .constant(""),
                prompts: [Text(verbatim: "Search for milk"), Text(verbatim: "Search for bread")],
                isFocused: $isSearching,
                accessories: [SearchField.Accessory(String("Camera"), systemImage: "camera") {}]
            )
            .log(log)
            .onAppear {
                isSearching = true
            }
        }
    }

    /// The rotating prompts' initialiser took the accessories but no focus: a field whose prompts take turns couldn't
    /// be the app's to focus.
    @Test("The rotating prompts' initialiser takes the app's focus too: set, the keyboard is in the field")
    func appFocusWithPrompts() {
        let log = ComponentLog()
        let drawn = WindowedView(SearchingWithPrompts(log: log.log))
        defer { drawn.close() }
        drawn.settle { drawn.isEditingText }
        #expect(drawn.isEditingText)
        #expect(log.written == [LogCoverageTests.Written(.debug, "focusChanged isFocused=true")])
    }

    /// The field's accessories came through initialisers of their own, which took no focus: a field with a camera
    /// couldn't be the app's to focus.
    @Test("One initialiser takes the app's focus and its accessories: set, the keyboard is in a field with a camera")
    func appFocusWithAccessories() {
        let log = ComponentLog()
        let drawn = WindowedView(SearchingWithCamera(log: log.log))
        defer { drawn.close() }
        drawn.settle { drawn.isEditingText }
        #expect(drawn.isEditingText)
        #expect(log.written == [LogCoverageTests.Written(.debug, "focusChanged isFocused=true")])
    }

    /// The field kept its focus to itself: an app had no way to put the keyboard in it.
    @Test("The app's focus is the field's: set, the keyboard is in the field, and the field writes that it's focused")
    func appFocus() {
        let log = ComponentLog()
        let drawn = WindowedView(Searching(log: log.log))
        defer { drawn.close() }
        drawn.settle { drawn.isEditingText }
        #expect(drawn.isEditingText)
        #expect(log.written == [LogCoverageTests.Written(.debug, "focusChanged isFocused=true")])
    }
}
#endif
