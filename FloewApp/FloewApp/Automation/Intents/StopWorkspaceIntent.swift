import AppIntents
import AppKit
import FloewCore

struct StopWorkspaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Save & Stop Floew Workspace"
    static var description = IntentDescription("Save the current window positions of a Floew Workspace's apps, then quit those apps.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Workspace")
    var workspace: WorkspaceEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let dispatcher = (NSApp.delegate as? AppDelegate)?.automationDispatcher else {
            return .result(dialog: "Floew is not ready.")
        }
        let outcome = await dispatcher.dispatchFromIntent(
            .stopAndSaveWorkspace(.uuid(workspace.id))
        )
        return .result(dialog: dialog(for: outcome, name: workspace.name))
    }

    private func dialog(for outcome: AutomationOutcome, name: String) -> IntentDialog {
        switch outcome {
        case .ok:
            return IntentDialog("Saved \(name) window positions and stopped its apps.")
        case .blockedByMissingAX:
            return IntentDialog("Floew needs Accessibility permission.")
        case .notFoundWorkspace(let n), .notFoundLayout(let n), .invalidArgument(let n):
            return IntentDialog("Could not stop \(name): \(n).")
        case .blockedByFreeMode:
            return IntentDialog("Floew is in Free Mode.")
        case .okWithValue:
            return IntentDialog("Saved and stopped \(name).")
        }
    }
}
