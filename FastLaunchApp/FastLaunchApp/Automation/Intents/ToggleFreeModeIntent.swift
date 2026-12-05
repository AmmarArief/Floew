import AppIntents
import AppKit
import FastLaunchCore

struct ToggleFreeModeIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Free Mode"
    static var description = IntentDescription("Toggle FastLaunch Free Mode — pauses or resumes all automatic FastLaunch behavior.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let dispatcher = (NSApp.delegate as? AppDelegate)?.automationDispatcher else {
            return .result(dialog: "FastLaunch is not ready.")
        }
        let outcome = await dispatcher.dispatchFromIntent(.toggleFreeMode)
        let isOn = (NSApp.delegate as? AppDelegate)?.coordinator.freeMode ?? false
        switch outcome {
        case .ok:
            return .result(dialog: isOn ? "Free Mode on." : "Free Mode off.")
        default:
            return .result(dialog: "Could not toggle Free Mode.")
        }
    }
}
