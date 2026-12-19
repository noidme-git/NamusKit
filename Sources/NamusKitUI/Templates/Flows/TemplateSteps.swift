import SwiftUI

/// A step of a task the templates take people through, drawn in place of the step before: the new step fades in as
/// the old one fades out, in the theme's standard motion, so people see the screen move on without a slide that
/// Reduce Motion would have to take away.
///
/// The one owner of how a template's steps change, so a flow of steps and a sign-in move on alike.
struct TemplateStepContainer<Step: Hashable, Content: View>: View {
    /// The step shown: a new step replaces the content, with the fade.
    let step: Step
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            content
                .id(step)
                .motionTransition(.opacity)
        }
        .motion(.standard, value: step)
    }
}

/// The templates' Back for a task in steps: the toolbar's button while `isShown`, in place of the navigation's own,
/// which would leave the task rather than go back a step.
struct TemplateStepBack: ViewModifier {
    /// Whether there's a step to go back to.
    let isShown: Bool
    /// Goes back a step.
    let back: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isShown)
            .toolbar {
                if isShown {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            back()
                        } label: {
                            Label(TemplateStepsLook.backWords, systemImage: "chevron.backward")
                        }
                    }
                }
            }
    }
}

/// The words of a task in steps.
enum TemplateStepsLook {
    /// "Back": the toolbar button that goes to the step before. Keyed to the flow of steps, which said it first.
    static var backWords: LocalizedStringResource {
        LocalizedStringResource(
            "step-flow-template.back",
            defaultValue: "Back",
            bundle: #bundle,
            comment: """
                The button at the top of a task done in steps, such as checkout, that goes back to the step before.
                """
        )
    }
}
