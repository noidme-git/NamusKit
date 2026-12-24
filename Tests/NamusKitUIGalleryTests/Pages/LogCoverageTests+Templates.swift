import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What one of the template samples writes: one case for each template, which a lookup would hide.
    static func templateDuty(of sample: TemplateSample) -> Duty {
        switch sample {
        case .listTemplate, .listTemplateLoading, .listTemplateOffline, .listTemplateEmpty: .writes(.listTemplate)
        case .gridTemplate, .gridTemplateLoading, .gridTemplateModules, .gridTemplatePageFailed: .writes(.gridTemplate)
        case .detailTemplate: .writes(.detailTemplate)
        case .stepFlowTemplate: .writes(.stepFlowTemplate)
        case .infoTemplate: .writes(.infoTemplate)
        case .settingsTemplate: .writes(.settingsTemplate)
        case .formTemplate: .writes(.formTemplate)
        case .searchTemplate, .searchTemplateIdle: .writes(.searchTemplate)
        case .outcomeTemplate: .writes(.outcomeTemplate)
        case .signInTemplate: .writes(.signInTemplate)
        case .callTemplate: .writes(.callTemplate)
        case .discoveryTemplate: .writes(.discoveryTemplate)
        case .conversationTemplate: .writes(.conversationTemplate)
        case .onboardingTemplate: .writes(.onboardingTemplate)
        case .lockTemplate: .writes(.lockTemplate)
        case .shareCodeTemplate: .writes(.shareCodeTemplate)
        case .mediaSendTemplate: .writes(.mediaSendTemplate)
        case .placePickerTemplate: .writes(.placePickerTemplate)
        case .tabbedTemplate: .writes(.tabbedTemplate)
        case .pagedFeedTemplate: .writes(.pagedFeedTemplate)
        case .sheetTemplate: .writes(.sheetTemplate)
        case .categoryBrowserTemplate: .writes(.categoryBrowserTemplate)
        case .cameraTemplate: .writes(.cameraTemplate)
        case .liveStreamTemplate: .writes(.liveStreamTemplate)
        case .liveProgressTemplate: .silent(.liveProgressTemplate)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    // MARK: - Driving the templates, as ``drive(_:into:)`` asks

    /// Draws a ``ListTemplate`` loading, then with three rows and five, then failed, then gone; then pulls it and asks
    /// it for more through the seams its views call.
    static func driveListTemplate(_ log: Log) -> [Written] {
        func list(_ phase: ContentPhase, rows: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ListTemplate(phase: phase) {
                    ForEach(0..<rows, id: \.self) { row in
                        Text(verbatim: "\(appText) \(row)")
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(list(.loading, rows: 0))
        stage.show(list(.loaded, rows: 3))
        stage.show(list(.loaded, rows: 5))
        stage.show(list(.failed, rows: 5))
        stage.show(list(.failed, rows: 5, isShown: false))
        let events = ListTemplateEvents(log: log)
        pull(events)
        TemplatePager().endAppeared(count: 0, loadMore: {}, events: events)
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.debug, "rowCount count=3"),
            Written(.debug, "rowCount count=5"),
            Written(.notice, "phaseChanged phase=failed"),
            Written(.warning, "failedShown"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled"),
            Written(.debug, "loadMoreRequested request=1")
        ]
    }

    /// Draws a ``GridTemplate`` with a module above its cards a phone's width, then a tablet's, then offline, then
    /// gone; then one with no more to ask for, so its end row shows, as it's drawn and goes. A lazy stack brings the
    /// module and the end row into view in no set order, so each has a grid of its own.
    static func driveGridTemplate(_ log: Log) -> [Written] {
        func grid(width: CGFloat, phase: ContentPhase = .loaded, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                GridTemplate(phase: phase) {
                    ForEach(0..<4, id: \.self) { card in
                        Text(verbatim: "\(appText) \(card)")
                    }
                } modules: {
                    Text(verbatim: appText)
                }
                .frame(width: width, height: 640)
            }
            .log(log)
        }
        let stage = Stage(grid(width: 390))
        stage.show(grid(width: 820))
        stage.show(grid(width: 820, phase: .offline(lastUpdated: nil)))
        stage.show(grid(width: 820, isShown: false))
        // The end row on a grid of its own: lazy rows appear in no set order, so it never races the module.
        func ended(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                GridTemplate {
                    Text(verbatim: appText)
                } end: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let end = Stage(ended(isShown: true))
        end.show(ended(isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "columns count=2"),
            Written(.debug, "moduleVisible index=0"),
            Written(.debug, "columns count=4"),
            Written(.notice, "phaseChanged phase=offline"),
            Written(.notice, "disappeared"),
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "columns count=2"),
            Written(.debug, "reachedEnd"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``DetailTemplate`` loading, then loaded, which brings its one section into view, then gone; then
    /// pulls it.
    static func driveDetailTemplate(_ log: Log) -> [Written] {
        func detail(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                DetailTemplate(phase: phase) {
                    Section {
                        Text(verbatim: appText)
                    } header: {
                        Text(verbatim: appText)
                    }
                } header: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(detail(.loading))
        stage.show(detail(.loaded))
        stage.show(detail(.loaded, isShown: false))
        pull(DetailTemplateEvents(log: log))
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "sectionVisible index=0"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled")
        ]
    }

    /// Draws a ``StepFlowTemplate`` on its first step, then its second, then its first again, where it tries to go on
    /// through the proxy its bar is given, though the step doesn't let it; then gone.
    static func driveStepFlowTemplate(_ log: Log) -> [Written] {
        let kept = KeptFlowProxy()
        func flow(step: Int, canContinue: Bool = true, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                StepFlowTemplate(step: .constant(step), count: 3, canContinue: canContinue) {
                    Text(verbatim: appText)
                } summary: {
                    Text(verbatim: appText)
                } bar: { proxy in
                    kept.keep(proxy)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(flow(step: 0))
        stage.show(flow(step: 1))
        stage.show(flow(step: 0, canContinue: false))
        kept.proxy?.next()
        stage.show(flow(step: 0, canContinue: false))
        stage.show(flow(step: 0, canContinue: false, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "navigated from=1 to=2"),
            Written(.notice, "navigated from=2 to=1"),
            Written(.warning, "stepBlocked step=1"),
            Written(.notice, "disappeared")
        ]
    }

    /// Pulls the template `events` writes for to refresh, through the step its pull to refresh runs, with a refresh
    /// that returns at once.
    private static func pull<Events: TemplateEvents>(_ events: Events) {
        Task.immediate {
            await TemplateRefresh<Events>.pull({}, events: events)
        }
    }

    /// Draws an ``InfoTemplate`` loading, then loaded, which brings its one section into view, then gone; then pulls
    /// it.
    static func driveInfoTemplate(_ log: Log) -> [Written] {
        func info(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                InfoTemplate(appText, subtitle: Text(verbatim: appText), phase: phase) {
                    Section {
                        Text(verbatim: appText)
                    } header: {
                        Text(verbatim: appText)
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(info(.loading))
        stage.show(info(.loaded))
        stage.show(info(.loaded, isShown: false))
        pull(InfoTemplateEvents(log: log))
        return [
            Written(.notice, "appeared phase=loading"),
            Written(.notice, "phaseChanged phase=loaded"),
            Written(.notice, "sectionVisible index=0"),
            Written(.notice, "disappeared"),
            Written(.info, "refreshPulled")
        ]
    }

    /// Draws a ``SettingsTemplate`` with three rows, each a button, and taps the third as its button runs; then
    /// searched down to one and to none, which leaves its phase as it is, then gone.
    static func driveSettingsTemplate(_ log: Log) -> [Written] {
        let kept = KeptRowTaps()
        func settings(query: String, rows: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SettingsTemplate(searchText: .constant(query)) {
                    Section {
                        ForEach(0..<rows, id: \.self) { row in
                            Button {} label: { Text(verbatim: "\(appText) \(row)") }
                        }
                    } header: {
                        Text(verbatim: appText)
                    }
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(settings(query: "", rows: 3))
        stage.show(settings(query: "", rows: 3))
        kept.handles.last?.tap.tapped?()
        // A collapsible section opened, through the seam its header's binding reports to.
        SettingsTemplateLook.report(log: log).sectionToggled?(0, true)
        stage.show(settings(query: appText, rows: 1))
        stage.show(settings(query: appText, rows: 0))
        stage.show(settings(query: appText, rows: 0, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "rowTapped section=0 index=2"),
            Written(.info, "sectionToggled section=0 isExpanded=true"),
            Written(.debug, "searched resultCount=1"),
            Written(.debug, "searched resultCount=0"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``FormTemplate`` with two fields in error and saves through its bar's proxy, then hides it; then saves
    /// with a save that works and one that throws, and answers leaving each way, through the seams its views call.
    static func driveFormTemplate(_ log: Log) -> [Written] {
        let kept = KeptFormProxy()
        func form(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                FormHost(problems: [.name, .phone], kept: kept)
                    .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(form())
        kept.proxy?.save()
        stage.show(form(isShown: false))
        let events = FormTemplateEvents(log: log)
        // Saves that don't wait end as they start.
        FormTemplateLook.save(HeldValue(FormSaveState()).binding, problemCount: 0, events: events, save: {})
        FormTemplateLook.save(HeldValue(FormSaveState()).binding, problemCount: 0, events: events) {
            throw CoverageFailure.offline
        }
        FormTemplateLook.answer(discards: false, events: events) {}
        FormTemplateLook.answer(discards: true, events: events) {}
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "saveTapped"),
            Written(.warning, "validationFailed fieldCount=2"),
            Written(.notice, "disappeared"),
            Written(.info, "saveTapped"),
            Written(.info, "saved"),
            Written(.info, "saveTapped"),
            Written(.error, "saveFailed error=CoverageFailure.offline"),
            Written(.info, "discardCancelled"),
            Written(.info, "discardConfirmed")
        ]
    }

    /// Draws a ``SearchTemplate`` with nothing typed, then with results, two buttons, and opens the second as its
    /// button runs; then finding nothing, then failed, then gone; then chooses a scope through the binding its scope
    /// bar sets.
    static func driveSearchTemplate(_ log: Log) -> [Written] {
        let kept = KeptRowTaps()
        func search(_ query: String, _ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SearchTemplate(text: .constant(query), phase: phase) {
                    Section {
                        Button {} label: { Text(verbatim: appText) }
                        Button {} label: { Text(verbatim: appText) }
                    } header: {
                        Text(verbatim: appText)
                    }
                } suggestions: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(search("", .loaded))
        stage.show(search(appText, .loaded))
        stage.show(search(appText, .loaded))
        kept.handles.last?.tap.tapped?()
        stage.show(search(appText, .empty))
        stage.show(search(appText, .failed))
        stage.show(search(appText, .failed, isShown: false))
        let scope = SearchTemplateLook.scopeChoice(HeldValue(0).binding, scopes: [0, 1], log: log)
        scope?.wrappedValue = 1
        // The search's first step is written as it's first drawn, before the frame writes that it appeared; its steps
        // after that leave the screen's phase as it is, until the results fail.
        return [
            Written(.debug, "searchPhase phase=idle"),
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "searchPhase phase=results"),
            Written(.info, "resultOpened section=0 index=1"),
            Written(.debug, "searchPhase phase=noResults"),
            Written(.notice, "phaseChanged phase=failed"),
            Written(.warning, "failedShown"),
            Written(.debug, "searchPhase phase=results"),
            Written(.notice, "disappeared"),
            Written(.info, "scopeChosen index=1")
        ]
    }
}

/// Keeps the proxy a flow hands its bar, as an app's bar holds it to act on.
@MainActor
private final class KeptFlowProxy {
    var proxy: StepFlowProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: StepFlowProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}
