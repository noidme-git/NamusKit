import NamusKitUI
import SwiftUI

/// A page as its preview shows it: in the shell, starting in the page's gallery state, every level of its log in the
/// shell's console, its images from the gallery's loader. It keeps the state, the settings and the console, as an app
/// keeps a scene's, and gives the log at its root, outside the theme, as an app does.
struct PagePreview<Shown: PageState, Page: View>: View {
    private let page: PageSample
    private let content: @MainActor (Shown) -> Page

    @State private var state = Shown.gallery
    @State private var settings = PageSettings()
    @State private var console = PageConsole()
    @State private var images = SampleImageLoader()

    /// The preview of `page`, drawing `content` for the state chosen.
    init(_ page: PageSample, @ViewBuilder content: @escaping @MainActor (Shown) -> Page) {
        self.page = page
        self.content = content
    }

    var body: some View {
        PageShell(page, state: $state, settings: $settings, console: console, content: content)
            .imageLoader(images)
            .log(console.log)
    }
}

/// Every page in its shell, listed by the folder it sits in: the pages' index, opened from its own preview.
struct PageGallery: View {
    @State private var selection: PageSample? = PageSample.allCases.first

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(PageSample.Folder.allCases, id: \.self) { folder in
                    Section {
                        ForEach(PageSample.allCases.filter { $0.folder == folder }) { page in
                            Text(verbatim: page.title)
                        }
                    } header: {
                        Text(verbatim: folder.title)
                    }
                }
            }
            .navigationTitle(Text(verbatim: "Pages"))
        } detail: {
            if let selection {
                PageSampleRoot(sample: selection)
            } else {
                Text(verbatim: "Choose a page")
                    .textRole(.secondary)
            }
        }
    }
}

#Preview("Pages") {
    PageGallery()
}
