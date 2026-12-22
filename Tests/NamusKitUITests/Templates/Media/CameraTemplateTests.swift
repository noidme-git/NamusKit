import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The camera screen: the app's camera full screen with its overlay over it and its controls at the bottom, read
/// first; the app's content in their place where the camera can't be used; what it writes of its mode, of a camera it
/// can't use and of the results; the results' count announced once; in both directions and at the largest text size.
@MainActor
struct CameraTemplateTests {
    typealias Written = LogCoverageTests.Written

    /// A camera screen whose controls are the red probe, its overlay the blue one, and the app's content for a camera
    /// it can't use a word of the app's.
    static func camera(
        mode: CameraMode = .capture,
        permission: PermissionStatus = .authorized,
        picker: Bool = false
    ) -> some View {
        CameraTemplate(mode: mode, permission: permission) {
            Color.black
        } overlay: {
            ComponentDirection.probe(ComponentDirection.blue)
        } controls: {
            ComponentDirection.probe(ComponentDirection.red)
        } picker: {
            if picker {
                Text(verbatim: "Shades")
            }
        } unavailable: {
            Text(verbatim: LogCoverageTests.appText)
        }
        .frame(width: 390, height: 640)
    }

    @Test("The camera shows where the person allowed it, in full or in part; else the app's content in its place")
    func showsCamera() {
        #expect(CameraTemplateLook.showsCamera(.authorized))
        #expect(CameraTemplateLook.showsCamera(.limited))
        #expect(!CameraTemplateLook.showsCamera(.notDetermined))
        #expect(!CameraTemplateLook.showsCamera(.denied))
        #expect(!CameraTemplateLook.showsCamera(.restricted))
    }

    @Test(
        "Drawn, the overlay sits over the camera and the controls under it, at the bottom",
        arguments: ComponentDirection.directions
    )
    func controlsUnderOverlay(direction: LayoutDirection) throws {
        let pixels = try ComponentDirection.draw(Self.camera(), in: .solid, direction: direction)
        let overlay = try #require(pixels.rows(showing: ComponentDirection.blue).last)
        let controls = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(overlay < controls)
        // The controls in the screen's lower half.
        #expect(controls > pixels.height / 2)
    }

    @Test("Where the camera can't be used, neither its overlay nor its controls show", arguments: [
        PermissionStatus.notDetermined, .denied, .restricted
    ])
    func unavailableHidesControls(permission: PermissionStatus) throws {
        let pixels = try ComponentDirection.draw(
            Self.camera(permission: permission),
            in: .solid,
            direction: .leftToRight
        )
        #expect(pixels.rows(showing: ComponentDirection.red).isEmpty)
        #expect(pixels.rows(showing: ComponentDirection.blue).isEmpty)
    }

    @Test("VoiceOver reads the controls first, skips the camera's picture, then reads the overlay as the app made it")
    func readingOrder() {
        let applied = AppliedAccessibilityReading.values(in: Self.camera())
        #expect(applied.contains(TemplateStageLook.chrome(isShown: true, readsFirst: true)))
        #expect(applied.contains(CameraTemplateLook.cameraAccessibility))
        #expect(CameraTemplateLook.cameraAccessibility.isHidden)
        #expect(applied.contains(TemplateFrameLook.frame))
    }

    @Test("It writes its mode at notice as it shows and as it changes, and goes, never the app's words")
    func writesMode() {
        let log = ComponentLog()
        func camera(_ mode: CameraMode, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                Self.camera(mode: mode)
            }
            .log(log.log)
        }
        let stage = Stage(camera(.scan))
        stage.show(camera(.tryOn))
        stage.show(camera(.tryOn, isShown: false))
        let own = log.sink.entries.filter { $0.category == CameraTemplateEvents.category }.map(Written.init)
        #expect(own.filter { $0.message.hasPrefix("modeShown") } == [
            Written(.notice, "modeShown mode=scan"),
            Written(.notice, "modeShown mode=tryOn")
        ])
        #expect(own.filter { !$0.message.hasPrefix("modeShown") } == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A camera the person or the device doesn't allow is a warning, with the permission; before asking, none")
    func writesUnavailable() {
        let log = ComponentLog()
        func camera(_ permission: PermissionStatus) -> some View {
            Self.camera(permission: permission).log(log.log)
        }
        let stage = Stage(camera(.notDetermined))
        stage.show(camera(.denied))
        stage.show(camera(.authorized))
        stage.show(camera(.restricted))
        let warnings = log.sink.entries.filter {
            $0.category == CameraTemplateEvents.category && $0.level == .warning
        }
        #expect(warnings.map(Written.init) == [
            Written(.warning, "cameraUnavailable permission=denied"),
            Written(.warning, "cameraUnavailable permission=restricted")
        ])
    }

    @Test("The results' count is announced once, in the reader's language, and written in bands at debug")
    func resultsAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        CameraTemplateLook.announceResults(
            12,
            in: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: CameraTemplateEvents(log: log.log)
        )
        CameraTemplateLook.announceResults(
            1,
            in: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: CameraTemplateEvents(log: log.log)
        )
        #expect(heard.words == ["12 items", "1 item"])
        #expect(log.written == [Written(.debug, "results band=many"), Written(.debug, "results band=one")])
    }

    /// The count was announced each time it changed while the results showed: a live camera moving over a shelf cut
    /// into VoiceOver with a new count many times a second.
    @Test("The count is announced as the results show; while they show, only as its band changes, and never live")
    func announcedOnce() {
        typealias Results = CameraTemplateLook.Results
        func announced(_ old: Results?, _ new: Results, _ mode: CameraMode = .capture) -> Int? {
            CameraTemplateLook.announcedCount(from: old, to: new, mode: mode)
        }
        let shown12 = Results(isShowing: true, count: 12)
        for mode in CameraMode.allCases {
            // Shown as the screen appears, and shown again after hidden: in every mode.
            #expect(announced(nil, shown12, mode) == 12, "\(mode)")
            #expect(announced(Results(isShowing: false, count: 4), shown12, mode) == 12, "\(mode)")
            // A count in the same band, the same results, hidden, or a count changing while hidden: nothing.
            #expect(announced(shown12, Results(isShowing: true, count: 15), mode) == nil, "\(mode)")
            #expect(announced(shown12, shown12, mode) == nil, "\(mode)")
            #expect(announced(shown12, Results(isShowing: false, count: 12), mode) == nil, "\(mode)")
            #expect(announced(nil, Results(isShowing: false, count: 4), mode) == nil, "\(mode)")
        }
        // The results came in after the sheet showed empty: a new band, said once.
        #expect(announced(Results(isShowing: true, count: 0), shown12) == 12)
        #expect(announced(shown12, Results(isShowing: true, count: 3), .scan) == 3)
        // A live camera's results change as it moves: after they first show, nothing more until they show again.
        #expect(announced(Results(isShowing: true, count: 0), shown12, .live) == nil)
        #expect(announced(shown12, Results(isShowing: true, count: 1), .live) == nil)
    }

    @Test("Drawn, a live camera's results are heard once as they show, however their count moves; a capture's by band")
    func drawnAnnouncements() {
        func heard(_ mode: CameraMode, counts: [Int]) -> [String] {
            let heard = HeardAnnouncements()
            func camera(_ count: Int) -> some View {
                CameraTemplate(mode: mode, resultCount: count, isShowingResults: .constant(true)) {
                    Color.black
                } controls: {
                    EmptyView()
                }
                .frame(width: 390, height: 640)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
            }
            let stage = Stage(camera(counts[0]))
            for count in counts.dropFirst() {
                stage.show(camera(count))
            }
            return heard.words
        }
        #expect(heard(.live, counts: [3, 4, 7, 12, 2]) == ["3 items"])
        #expect(heard(.capture, counts: [3, 4, 12]) == ["3 items", "12 items"])
    }

    @Test("Try-on's picker of shades sits above the controls", arguments: [CameraMode.tryOn])
    func pickerAboveControls(mode: CameraMode) throws {
        let view = CameraTemplate(mode: mode) {
            Color.black
        } controls: {
            ComponentDirection.probe(ComponentDirection.red)
        } picker: {
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        let picker = try #require(pixels.rows(showing: ComponentDirection.blue).last)
        let controls = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(picker < controls)
    }

    @Test("At the largest text size the controls and the picker still show, the controls at the bottom")
    func largestText() throws {
        let view = Self.camera(mode: .tryOn, picker: true).environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        let controls = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(controls > pixels.height / 2)
    }
}
