import Combine
import Foundation
import FloewCore
import class FloewCore.Cancellable

/// SwiftUI-friendly adapter around `SettingsStore`. Republishes the current
/// `AnimationConfig` so SwiftUI can bind to it. See `LayoutStoreViewModel`
/// for an explanation of the `import class FloewCore.Cancellable` shadowing.
@MainActor
final class SettingsStoreViewModel: ObservableObject {
    let store: SettingsStore
    @Published private(set) var animation: AnimationConfig
    @Published private(set) var dragSwap: DragSwapConfig
    @Published private(set) var diagnosticsEnabled: Bool
    @Published private(set) var dockReserveAllDisplays: Bool
    @Published private(set) var language: AppLanguage
    @Published private(set) var keepAwake: KeepAwakeConfig
    @Published private(set) var general: GeneralConfig
    @Published private(set) var ports: PortsConfig
    @Published private(set) var menuBar: MenuBarConfig
    @Published private(set) var sound: SoundConfig
    @Published private(set) var radar: RadarConfig
    /// Set by `AppDelegate` so toggling `diagnosticsEnabled` from the
    /// AboutTab can drain the writer + delete artifacts (off) or recreate
    /// the writer with a fresh salt (on). Async because disable awaits
    /// the writer's drain.
    var onDiagnosticsToggle: ((Bool) async -> Void)?
    private var token: Cancellable?

    init(store: SettingsStore) {
        self.store = store
        self.animation = store.animation
        self.dragSwap = store.dragSwap
        self.diagnosticsEnabled = store.diagnosticsEnabled
        self.dockReserveAllDisplays = store.dockReserveAllDisplays
        self.language = store.language
        self.keepAwake = store.keepAwake
        self.general = store.general
        self.ports = store.ports
        self.menuBar = store.menuBar
        self.sound = store.sound
        self.radar = store.radar
        let weakSelf = WeakBox(self)
        self.token = store.onChange {
            Task { @MainActor in
                guard let strong = weakSelf.value else { return }
                strong.animation = strong.store.animation
                strong.dragSwap = strong.store.dragSwap
                strong.diagnosticsEnabled = strong.store.diagnosticsEnabled
                strong.dockReserveAllDisplays = strong.store.dockReserveAllDisplays
                strong.language = strong.store.language
                strong.keepAwake = strong.store.keepAwake
                strong.general = strong.store.general
                strong.ports = strong.store.ports
                strong.menuBar = strong.store.menuBar
                strong.sound = strong.store.sound
                strong.radar = strong.store.radar
            }
        }
    }

    func setLanguage(_ value: AppLanguage) {
        guard value != store.language else { return }
        self.language = value
        try? store.setLanguage(value)
    }

    func setKeepAwake(_ config: KeepAwakeConfig) {
        guard config != store.keepAwake else { return }
        self.keepAwake = config
        try? store.setKeepAwake(config)
    }

    func setGeneral(_ config: GeneralConfig) {
        guard config != store.general else { return }
        self.general = config
        try? store.setGeneral(config)
    }

    func setPorts(_ config: PortsConfig) {
        guard config != store.ports else { return }
        self.ports = config
        try? store.setPorts(config)
    }

    func setMenuBar(_ config: MenuBarConfig) {
        guard config != store.menuBar else { return }
        self.menuBar = config
        try? store.setMenuBar(config)
    }

    func setSound(_ config: SoundConfig) {
        guard config != store.sound else { return }
        self.sound = config
        try? store.setSound(config)
    }

    func setRadar(_ config: RadarConfig) {
        guard config != store.radar else { return }
        self.radar = config
        try? store.setRadar(config)
    }

    func setDiagnosticsEnabled(_ value: Bool) async {
        guard value != store.diagnosticsEnabled else { return }
        try? store.setDiagnosticsEnabled(value)
        await onDiagnosticsToggle?(value)
    }
}

private final class WeakBox<T: AnyObject> {
    weak var value: T?
    init(_ value: T) { self.value = value }
}
