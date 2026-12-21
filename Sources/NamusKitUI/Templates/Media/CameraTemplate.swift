import NamusKitCore
import SwiftUI

/// A camera screen: the app's camera full screen, the app's overlay and region over it, its controls at the bottom,
/// and the results in a sheet that rises over it.
///
/// The camera session, AR and face tracking stay the app's; the template draws the frame around them. The app passes
/// what the screen is for, a ``CameraMode``, and fills the slots that task uses:
///
/// - `camera`: the app's preview, edge to edge, under the bars and the safe areas; or the photo just taken, where
///   people adjust it.
/// - `overlay`: over the camera, such as where to aim and what was found, or the app's AR view; it says what it shows.
/// - `region`: over a photo taken, the app's control for the part of it that counts.
/// - `controls`: at the bottom, on the theme's scrim over media, such as a ``ShutterButton`` with the app's buttons.
/// - `picker`: above the controls, such as a ``SwatchPicker`` of shades to try on.
/// - `results`: what was found, such as a ``SheetTemplate`` of a ``Shelf`` or a grid, which rises over the camera in
///   a sheet while `isShowingResults` is true: at the sheet template's medium height first, the camera still in use
///   above it, and growing as people drag it.
/// - `unavailable`: what shows in place of the camera, its overlay and its controls while the person or the device
///   doesn't allow the camera, such as a ``PermissionPrompt`` with the same status.
///
/// ```swift
/// CameraTemplate(
///     mode: .capture,
///     permission: cameraStatus,
///     resultCount: matches.count,
///     isShowingResults: $showsMatches
/// ) {
///     CameraPreview(session)
/// } controls: {
///     ShutterButton(isRecording: $isRecording) { takePhoto() } onVideoStart: { record() } onVideoStop: { stop() }
/// } results: {
///     SheetTemplate("Similar items") {
///         Shelf("Matches", items: matches) { product in ProductCard(product) { open(product) } }
///     }
/// } unavailable: {
///     PermissionPrompt("Search with your camera", systemImage: "camera.fill", status: cameraStatus) {
///         FeatureRow("Find it by its photo", systemImage: "magnifyingglass")
///     } request: { await requestCamera() } openSettings: { openSettings() }
/// }
/// ```
///
/// - States: each mode; the camera allowed, or not yet asked, said no to or not allowed on the device; results
///   shown or not.
/// - Interactions: the app's controls, picker, overlay and region; the results sheet dragged up or down.
///
/// VoiceOver reads the controls first, the picker with them, then the overlay and the region as the app made them,
/// then the results; it skips the camera's picture. As the results show it announces how many there are, once, "12
/// items". While they show it says so again only when the count moves to another band, none, one, a few or many, as
/// when the results come in after the sheet showed empty; and in the live mode, whose results change as the camera
/// moves, not until they show again. The controls and the picker take the screen's width, so they wrap at
/// accessibility text sizes as the app's controls do, and every part mirrors in right-to-left languages but the
/// camera. The template writes to the log under "ui.camera-template": at notice as it appears and goes, and its mode
/// as it shows and changes, `capture`, `live`, `scan` or `tryOn`; at warning a camera the person or the device doesn't
/// allow, with the permission; and at debug how many results there are, in bands, as they're announced. Never what
/// the camera sees, what was scanned or found, or the region chosen.
///
/// Don't use it to pick photos people already have, which is the system's photo picker, or to look over photos before
/// they're sent, which is a ``MediaSendTemplate``.
///
/// - Made of: the template screen and its stage, the app's camera edge to edge, its controls on the theme's scrim
///   over media, and the app's results in a sheet.
/// - Used by: an app's visual search, code scanning and try-on screens.
public struct CameraTemplate<
    Camera: View, Overlay: View, Controls: View, Picker: View, Region: View, Results: View, Unavailable: View
>: View {
    private let mode: CameraMode
    private let permission: PermissionStatus
    private let resultCount: Int
    private let isShowingResults: Binding<Bool>
    private let camera: Camera
    private let overlay: Overlay
    private let controls: Controls
    private let picker: Picker
    private let region: Region
    private let results: Results
    private let unavailable: Unavailable

    /// Creates a camera screen.
    ///
    /// - Parameters:
    ///   - mode: What the screen is for.
    ///   - permission: What the person let the app do with the camera, as the app last read it: allowed, the default,
    ///     shows the camera; anything that doesn't allow its use shows `unavailable` in its place.
    ///   - resultCount: How many results there are, which VoiceOver hears as they show; none by default.
    ///   - isShowingResults: Whether the results' sheet shows, which a swipe down sets to false; never by default.
    ///   - camera: The app's preview, or the photo just taken.
    ///   - overlay: What's drawn over the camera, such as where to aim and what was found; none by default.
    ///   - controls: The app's controls, at the bottom, such as a shutter.
    ///   - picker: What's chosen above the controls, such as shades to try on; none by default.
    ///   - region: The app's control for the part of a photo that counts; none by default.
    ///   - results: What was found, such as a ``SheetTemplate``, shown in the sheet; none by default.
    ///   - unavailable: What shows while the camera can't be used, such as a ``PermissionPrompt``; none by default.
    public init(
        mode: CameraMode,
        permission: PermissionStatus = .authorized,
        resultCount: Int = 0,
        isShowingResults: Binding<Bool> = .constant(false),
        @ViewBuilder camera: () -> Camera,
        @ViewBuilder overlay: () -> Overlay = { EmptyView() },
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder picker: () -> Picker = { EmptyView() },
        @ViewBuilder region: () -> Region = { EmptyView() },
        @ViewBuilder results: () -> Results = { EmptyView() },
        @ViewBuilder unavailable: () -> Unavailable = { EmptyView() }
    ) {
        self.mode = mode
        self.permission = permission
        self.resultCount = resultCount
        self.isShowingResults = isShowingResults
        self.camera = camera()
        self.overlay = overlay()
        self.controls = controls()
        self.picker = picker()
        self.region = region()
        self.results = results()
        self.unavailable = unavailable()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The camera screen.
    public var body: some View {
        let shown = CameraTemplateLook.Results(isShowing: isShowingResults.wrappedValue, count: resultCount)
        TemplateScreen(CameraTemplateEvents.self) { arrangement in
            if CameraTemplateLook.showsCamera(permission) {
                stage(margin: arrangement.margin)
            } else {
                unavailable
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: isShowingResults) {
            // The camera stays in use above the results while they stand at the medium height.
            results
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .onChange(of: mode, initial: true) { _, mode in
            CameraTemplateEvents(log: log).modeShown(mode)
        }
        .onChange(of: permission, initial: true) { _, permission in
            if CameraTemplateLook.warnsUnavailable(permission) {
                CameraTemplateEvents(log: log).cameraUnavailable(permission)
            }
        }
        .onAppear {
            announce(from: nil, to: shown)
        }
        .onChange(of: shown) { old, new in
            announce(from: old, to: new)
        }
    }

    /// The camera edge to edge, the overlay and the region over it, and the picker and the controls at the bottom,
    /// read first.
    private func stage(margin: CGFloat) -> some View {
        TemplateStage(readsFirst: .bottom) {
            camera
                .viewAccessibility(CameraTemplateLook.cameraAccessibility)
        } content: {
            ZStack {
                overlay
                region
            }
        } top: {
            EmptyView()
        } bottom: {
            VStack(spacing: theme.spacing.small) {
                picker
                controls
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, margin)
            .padding(.vertical, theme.spacing.small)
        }
    }

    /// Announces how many results there are where `new` asks for it after `old`, and writes it.
    private func announce(from old: CameraTemplateLook.Results?, to new: CameraTemplateLook.Results) {
        guard let count = CameraTemplateLook.announcedCount(from: old, to: new, mode: mode) else { return }
        CameraTemplateLook.announceResults(
            count,
            in: locale,
            announcer: announcer,
            events: CameraTemplateEvents(log: log)
        )
    }
}

/// A camera screen's rules: when the camera shows, what VoiceOver hears of it and of the results. Pure value code,
/// but for ``announceResults(_:in:announcer:events:)``, which announces and writes.
enum CameraTemplateLook {
    /// Where the results stand: whether their sheet shows, and how many there are.
    struct Results: Hashable, Sendable {
        /// Whether the results' sheet shows.
        let isShowing: Bool
        /// How many results there are.
        let count: Int
    }

    /// The camera's picture: skipped by VoiceOver, as the controls and the overlay say what it's for.
    static let cameraAccessibility = ViewAccessibility(isHidden: true)

    /// Whether the camera shows with `permission`: where the person allowed it, in full or in part.
    static func showsCamera(_ permission: PermissionStatus) -> Bool {
        permission.allowsUse
    }

    /// Whether `permission` is a camera the screen warns of: one the person said no to or the device doesn't allow.
    /// Before the app has asked, it's a question still to ask, not a problem.
    static func warnsUnavailable(_ permission: PermissionStatus) -> Bool {
        permission == .denied || permission == .restricted
    }

    /// How many results to announce as they stand at `new` after `old`, nil before they appeared, in `mode`: their
    /// count as they start to show; while they show, their count where it moved to another ``CountBand``, but never
    /// in the live mode, whose count changes as the camera moves; nil otherwise. So VoiceOver hears the results once,
    /// not each time one comes or goes.
    static func announcedCount(from old: Results?, to new: Results, mode: CameraMode) -> Int? {
        guard new.isShowing else { return nil }
        guard let old, old.isShowing else { return new.count }
        guard mode != .live, CountBand(old.count) != CountBand(new.count) else { return nil }
        return new.count
    }

    /// Announces `count` results, "12 items", in `locale` through `announcer`, and writes their band to `events`.
    @MainActor
    static func announceResults(_ count: Int, in locale: Locale, announcer: Announcer, events: CameraTemplateEvents) {
        var words = KitWords.items(count)
        words.locale = locale
        events.results(CountBand(count))
        announcer.announce(String(localized: words))
    }
}

/// What a camera screen writes to the log, under "ui.camera-template": the entries every template writes, its mode, a
/// camera it can't use and how many results there are. Never what the camera sees or what was found.
struct CameraTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.camera-template"

    let log: Log

    /// Events written to `log`, under the camera template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The screen shows in `mode`, as it appears and as its mode changes.
    func modeShown(_ mode: CameraMode) {
        log.notice("modeShown mode=\(name: mode)")
    }

    /// The camera can't be used with `permission`: the person said no, or the device doesn't allow it.
    func cameraUnavailable(_ permission: PermissionStatus) {
        log.warning("cameraUnavailable permission=\(name: permission)")
    }

    /// The results showed, or their count moved to another band, `band` many.
    func results(_ band: CountBand) {
        log.debug("results band=\(public: band)")
    }
}

#Preview("Camera template") {
    ThemesPreview {
        CameraTemplate(mode: .capture) {
            Color.gray
        } overlay: {
            ViewfinderFrame()
                .frame(width: 220, height: 220)
        } controls: {
            ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        }
        .frame(width: 390, height: 600)
    }
}
