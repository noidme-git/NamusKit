import NamusKitUI
import SwiftUI

/// A page in the gallery's shell: the page in a navigation stack, drawn as the shell's settings say, with three
/// switchers in a bar under the stack (the look, the page's state, and the log console) and the page's events written
/// to the log. The bar is outside the stack, so every page pushed onto it, such as checkout from the cart, keeps the
/// switchers.
///
/// The shell keeps nothing of its own but whether the console shows: the state and the settings are bindings, so a
/// preview keeps them and a test sets them, and the console is the one the host gave the page's log to. A state
/// switched to draws the page afresh in it, and every setting applies at once, with no transition. The console shows
/// in a sheet, at half the screen's height at first, so the page stays in view above it.
///
/// The settings reach everything below, the bar's menus and the console too, as a person's own settings would.
struct PageShell<Shown: PageState, Content: View>: View {
    private let page: PageSample
    @Binding private var state: Shown
    @Binding private var settings: PageSettings
    private let console: PageConsole?
    private let content: @MainActor (Shown) -> Content

    @State private var isConsolePresented = false

    /// A shell for `page`, drawing `content` for the state `state` holds, as `settings` say, with `console` behind the
    /// log button; no log button without one.
    init(
        _ page: PageSample,
        state: Binding<Shown>,
        settings: Binding<PageSettings>,
        console: PageConsole? = nil,
        @ViewBuilder content: @escaping @MainActor (Shown) -> Content
    ) {
        self.page = page
        _state = state
        _settings = settings
        self.console = console
        self.content = content
    }

    var body: some View {
        NavigationStack {
            content(state)
                .id(state)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PageShellBar(state: $state, settings: $settings, showsLog: console != nil) {
                isConsolePresented.toggle()
            }
        }
        .sheet(isPresented: $isConsolePresented) {
            if let console {
                PageConsoleView(console: console)
                    .presentationDetents([.medium, .large])
            }
        }
        .modifier(PageLogging(page: page, state: state, theme: settings.themeChoice))
        .pageSettings(settings)
    }
}

/// The shell's bar of switchers, under its navigation stack: the look, the page's state and, given a console, the log,
/// in the theme's bar surface and spacing.
private struct PageShellBar<Shown: PageState>: View {
    @Binding var state: Shown
    @Binding var settings: PageSettings
    let showsLog: Bool
    let openLog: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.large) {
            PageLookMenu(settings: $settings)
            PageStateMenu(state: $state)
            Spacer(minLength: 0)
            if showsLog {
                IconButton(String("Log"), systemImage: "list.bullet.rectangle", action: openLog)
            }
        }
        .padding(.horizontal, theme.spacing.medium)
        .padding(.vertical, theme.spacing.small)
        .surface(.bar)
    }
}

/// The shell's look switcher: the theme's family, light or dark, the direction, and each accessibility setting.
private struct PageLookMenu: View {
    @Binding var settings: PageSettings

    var body: some View {
        Menu(String("Look"), systemImage: "paintpalette") {
            Picker(String("Theme"), selection: $settings.family) {
                ForEach(Theme.Family.allCases, id: \.self) { family in
                    Text(verbatim: family.previewName)
                        .tag(family)
                }
            }
            Picker(String("Appearance"), selection: $settings.colorScheme) {
                Text(verbatim: "Light")
                    .tag(ColorScheme.light)
                Text(verbatim: "Dark")
                    .tag(ColorScheme.dark)
            }
            Toggle(String("Right to Left"), isOn: $settings.isRightToLeft)
            Section(String("Accessibility")) {
                Toggle(String("Increase Contrast"), isOn: $settings.increasesContrast)
                Toggle(String("Reduce Transparency"), isOn: $settings.reducesTransparency)
                Toggle(String("Reduce Motion"), isOn: $settings.reducesMotion)
                Toggle(String("Differentiate Without Color"), isOn: $settings.differentiatesWithoutColor)
                Toggle(String("Largest Text"), isOn: $settings.usesLargestText)
            }
        }
    }
}

/// The shell's state switcher: every state the page can be shown in.
private struct PageStateMenu<Shown: PageState>: View {
    @Binding var state: Shown

    var body: some View {
        Menu(String("State"), systemImage: "square.stack.3d.up") {
            Picker(String("State"), selection: $state) {
                ForEach(Shown.allCases, id: \.self) { state in
                    Text(verbatim: state.title)
                        .tag(state)
                }
            }
        }
    }
}
