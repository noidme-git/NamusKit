import NamusKitCore
import SwiftUI

/// The screen an app shows before the system asks for a permission, such as the camera, photos, contacts or location,
/// as Apple's guidelines ask: it says why, in the app's words, and offers one way on.
///
/// Before the system has asked, its button, "Continue", runs the app's `request`, which shows the system's own
/// question; it never says "Allow", which is the system's word, and it promises no reward. Once the person said no,
/// or allowed only part, such as some of their photos, the screen says so and its button, "Open Settings", runs the
/// app's way to its page in Settings, the one place the answer changes. Where the device doesn't allow it at all, it
/// says so and offers nothing. It never stands in the way of the rest of the app: the app shows it where it can be
/// closed or skipped, and moves on once the status allows use.
///
/// ```swift
/// PermissionPrompt("Take photos and videos", systemImage: "camera.fill", status: cameraStatus) {
///     FeatureRow("Share a moment", detail: Text("Send photos the moment you take them."), systemImage: "photo")
/// } request: {
///     cameraStatus = await camera.requestAccess() ? .authorized : .denied
/// } openSettings: {
///     openURL(settingsURL)
/// }
/// ```
///
/// - States: not asked yet; said no; part allowed; not allowed on the device; allowed, with no action. While the
///   system's question is up, Continue shows a spinner and waits for it.
/// - Interactions: Continue; Open Settings.
///
/// VoiceOver reads the title as a heading, then the reasons, what the screen says of the status, and the button, with
/// "In progress" as its value while the system's question is up, which it announces; it skips the symbol, which the
/// title explains. The words wrap at every text size, start at the leading edge, so they mirror in right-to-left
/// languages, and scroll where they're longer than the screen, with the button kept in view under them, on the bar
/// along the screen's bottom. It takes its spacing from the theme, and its bar's from ``ActionBarTokens``.
///
/// It writes to the log under "ui.permission-prompt": at notice the status it shows with; at debug each change of it;
/// at info Continue and Open Settings, with the status. Never what it's for or the app's words. Its note writes its
/// own under "ui.footnote", and its bar its own under "ui.action-bar".
///
/// Don't use it after the person allowed use: go on to the feature. Don't use it to ask again and again: the system
/// asks once, and after that only Settings changes the answer.
///
/// - Made of: an ``IconTile`` of the symbol, the title in the title text role with a ``TextMarkRoom``, the app's
///   reasons, such as ``FeatureRow``s, a ``Footnote`` for the status, and an ``ActionBar`` with its one action.
/// - Used by: an app's onboarding and the screens before it first uses the camera, photos, contacts or location.
public struct PermissionPrompt<Reasons: View>: View {
    private let title: Text
    private let systemImage: String
    private let status: PermissionStatus
    private let reasons: Reasons
    private let request: @MainActor () async -> Void
    private let openSettings: () -> Void

    /// Creates the screen shown before the system asks for a permission, titled by a localized string from the app's
    /// main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the permission lets the app do, such as "Take photos and videos".
    ///   - systemImage: The SF Symbol of what's asked for, such as "camera.fill".
    ///   - status: What the person allowed, as the app last read it from the system.
    ///   - reasons: Why the app asks, such as ``FeatureRow``s.
    ///   - request: What Continue does: show the system's question, and update `status` with its answer.
    ///   - openSettings: What Open Settings does: open the app's page in the Settings app.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        status: PermissionStatus,
        @ViewBuilder reasons: () -> Reasons,
        request: @escaping @MainActor () async -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.init(
            Text(titleKey),
            systemImage: systemImage,
            status: status,
            reasons: reasons,
            request: request,
            openSettings: openSettings
        )
    }

    /// Creates the screen shown before the system asks for a permission, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        status: PermissionStatus,
        @ViewBuilder reasons: () -> Reasons,
        request: @escaping @MainActor () async -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.init(
            Text(titleResource),
            systemImage: systemImage,
            status: status,
            reasons: reasons,
            request: request,
            openSettings: openSettings
        )
    }

    /// Creates the screen shown before the system asks for a permission, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        status: PermissionStatus,
        @ViewBuilder reasons: () -> Reasons,
        request: @escaping @MainActor () async -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.init(
            Text(title),
            systemImage: systemImage,
            status: status,
            reasons: reasons,
            request: request,
            openSettings: openSettings
        )
    }

    /// Creates the screen shown before the system asks for a permission, titled by a `Text` you have formatted or
    /// styled.
    public init(
        _ title: Text,
        systemImage: String,
        status: PermissionStatus,
        @ViewBuilder reasons: () -> Reasons,
        request: @escaping @MainActor () async -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            status: status,
            reasons: reasons(),
            request: request,
            openSettings: openSettings,
            isAsking: false
        )
    }

    /// The screen titled `title`, as the public initialisers make it, already waiting for the system's question where
    /// `isAsking`.
    init(
        title: Text,
        systemImage: String,
        status: PermissionStatus,
        reasons: Reasons,
        request: @escaping @MainActor () async -> Void,
        openSettings: @escaping () -> Void,
        isAsking: Bool
    ) {
        self.title = title
        self.systemImage = systemImage
        self.status = status
        self.reasons = reasons
        self.request = request
        self.openSettings = openSettings
        _isAsking = State(initialValue: isAsking)
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Whether the system's question is up: Continue shows a spinner and waits until the app's `request` returns.
    @State private var isAsking: Bool

    /// The screen.
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                IconTile(Icon(systemImage: systemImage, textStyle: .largeTitle), fill: .accent)
                    .viewAccessibility(PermissionPromptLook.symbolAccessibility)
                title
                    .textRole(.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textMarkRoom([.top, .horizontal])
                    .viewAccessibility(PermissionPromptLook.titleAccessibility)
                VStack(alignment: .leading, spacing: theme.spacing.medium) {
                    reasons
                }
                if let note = PermissionPromptLook.note(for: status) {
                    Footnote(note)
                }
            }
            .padding(theme.spacing.large)
        }
        .safeAreaInset(edge: .bottom) {
            if let action = PermissionPromptLook.action(for: status) {
                ActionBar(isLoading: isAsking, primary: BarAction(PermissionPromptLook.words(for: action)) {
                    run(action)
                })
            }
        }
        .onAppear {
            PermissionPromptEvents(log: log).shown(status: status)
        }
        .onChange(of: status) { old, new in
            PermissionPromptEvents(log: log).statusChanged(from: old, to: new)
        }
    }

    /// What the screen's one action does: Continue asks through the app, and the bar waits until the system's
    /// question is answered; Open Settings runs the app's way there.
    private func run(_ action: PermissionPromptLook.Action) {
        let events = PermissionPromptEvents(log: log)
        switch action {
        case .ask:
            isAsking = true
            Task { @MainActor in
                await PermissionPromptLook.ask(events: events, request: request)
                isAsking = false
            }
        case .openSettings:
            PermissionPromptLook.openSettings(status: status, events: events, openSettings: openSettings)
        }
    }
}

#Preview("Permission prompt") {
    ThemesPreview {
        HStack(alignment: .top, spacing: 16) {
            ForEach([PermissionStatus.notDetermined, .denied], id: \.self) { status in
                PermissionPrompt(Text(verbatim: "Take photos and videos"), systemImage: "camera.fill", status: status) {
                    FeatureRow(
                        Text(verbatim: "Share a moment"),
                        detail: Text(verbatim: "Send photos the moment you take them."),
                        systemImage: "photo"
                    )
                } request: {
                } openSettings: {
                }
                .frame(width: 320, height: 560)
            }
        }
    }
}
