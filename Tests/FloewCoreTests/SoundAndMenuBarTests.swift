import XCTest
@testable import FloewCore

// MARK: - Sound DSP

final class SoundDSPTests: XCTestCase {
    func testSoftLimiterPassesSignalsBelowKneeUntouched() {
        let cases: [(sample: Float, gain: Float)] = [
            (0.5, 1.0),
            (0.2, 2.0),
            (-0.5, 1.0),
            (-0.3, 2.0),
            (0.0, 2.0),
        ]
        for item in cases {
            XCTAssertEqual(
                SoundDSP.softLimitedSample(item.sample, gain: item.gain),
                item.sample * item.gain,
                accuracy: 0.000_001,
                "signals at or below the knee must pass through linearly"
            )
        }
    }

    func testSoftLimiterZeroGainSilencesEverything() {
        for sample: Float in [0, 0.25, -0.75, 1, -1] {
            XCTAssertEqual(SoundDSP.softLimitedSample(sample, gain: 0), 0)
        }
    }

    func testSoftLimiterKeepsTwoHundredPercentBoostBelowFullScale() {
        for sample: Float in [0.45, -0.45, 0.6, -0.6, 0.9, -0.9, 1, -1] {
            let output = SoundDSP.softLimitedSample(sample, gain: 2)
            XCTAssertLessThan(abs(output), 1.0, "boosted sample \(sample) must not clip")
            XCTAssertLessThan(abs(output), SoundDSP.softCeiling)
            XCTAssertGreaterThan(abs(output), SoundDSP.softKnee, "boosted sample \(sample) must stay loud")
        }
    }

    func testSoftLimiterPreservesSign() {
        XCTAssertGreaterThan(SoundDSP.softLimitedSample(0.95, gain: 2), 0)
        XCTAssertLessThan(SoundDSP.softLimitedSample(-0.95, gain: 2), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(0, gain: 2), 0)
    }

    func testSoftLimiterHandlesNonFiniteInputsDefensively() {
        XCTAssertEqual(SoundDSP.softLimitedSample(.nan, gain: 1), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(1, gain: .nan), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(.infinity, gain: 1), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(-.infinity, gain: 1), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(1, gain: .infinity), 0)
        XCTAssertEqual(SoundDSP.softLimitedSample(.greatestFiniteMagnitude, gain: 2), 0)
    }

    func testEffectiveGainUsesPerceptualCurveAndRespectsMuteAndSolo() {
        // Exact silence at 0% and sub-0.5% deadzone
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 0.0, isMuted: false, isSoloedByOther: false), 0)
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 0.004, isMuted: false, isSoloedByOther: false), 0)

        // Perceptual taper between 0% and 100% (human ear hears loudness logarithmically):
        // 50% must drop noticeably (~-12 to -14 dB, well below linear 0.50),
        // 25% must feel quiet (~-24 to -28 dB), 10% very quiet (~-40 dB).
        let g10 = SoundDSP.effectiveGain(volume: 0.10, isMuted: false, isSoloedByOther: false)
        let g25 = SoundDSP.effectiveGain(volume: 0.25, isMuted: false, isSoloedByOther: false)
        let g50 = SoundDSP.effectiveGain(volume: 0.50, isMuted: false, isSoloedByOther: false)
        let g75 = SoundDSP.effectiveGain(volume: 0.75, isMuted: false, isSoloedByOther: false)
        let g100 = SoundDSP.effectiveGain(volume: 1.00, isMuted: false, isSoloedByOther: false)

        XCTAssertGreaterThan(g10, 0)
        XCTAssertLessThan(g10, 0.02, "10% must sound genuinely quiet (~-40 dB), not linear 0.10 (-20 dB)")
        XCTAssertLessThan(g25, 0.08, "25% must drop ~24-28 dB, not linear 0.25 (-12 dB)")
        XCTAssertLessThan(g50, 0.28, "50% must drop ~12-14 dB, not linear 0.50 (-6 dB)")
        XCTAssertGreaterThan(g50, 0.16)
        XCTAssertLessThan(g75, 0.65)
        XCTAssertGreaterThan(g75, g50)
        XCTAssertEqual(g100, 1.0, accuracy: 0.000_1)

        // Boost above 100% stays continuous up to maxMultiplier
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 1.5, isMuted: false, isSoloedByOther: false), 1.5, accuracy: 0.000_1)
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 2.0, isMuted: false, isSoloedByOther: false), 2.0, accuracy: 0.000_1)

        // Mute, solo-by-other, clamp, and non-finite guards
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 0.75, isMuted: true, isSoloedByOther: false), 0)
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 0.75, isMuted: false, isSoloedByOther: true), 0)
        XCTAssertEqual(SoundDSP.effectiveGain(volume: 3.5, isMuted: false, isSoloedByOther: false), 2.0, accuracy: 0.000_1)
        XCTAssertEqual(SoundDSP.effectiveGain(volume: -2, isMuted: false, isSoloedByOther: false), 0)
        XCTAssertEqual(
            SoundDSP.effectiveGain(volume: 3, isMuted: false, isSoloedByOther: false, maxMultiplier: 1.5),
            1.5,
            accuracy: 0.000_1
        )
        XCTAssertEqual(SoundDSP.effectiveGain(volume: .nan, isMuted: false, isSoloedByOther: false), 0)
    }

    func testEffectiveGainIsMonotonicAcrossFullRange() {
        let steps: [Double] = [0.0, 0.01, 0.05, 0.1, 0.2, 0.35, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
        let gains = steps.map { SoundDSP.effectiveGain(volume: $0, isMuted: false, isSoloedByOther: false) }
        for index in 1..<gains.count {
            XCTAssertGreaterThan(gains[index], gains[index - 1], "gain must increase strictly at step \(steps[index])")
        }
    }

    func testPeakToMeterLevelMapsDecibelRange() {
        XCTAssertEqual(SoundDSP.peakToMeterLevel(0), 0)
        XCTAssertEqual(SoundDSP.peakToMeterLevel(0.001), 0, "below the -54 dB noise floor reads empty")
        XCTAssertEqual(SoundDSP.peakToMeterLevel(1.0), 1.0, accuracy: 0.000_001)
        XCTAssertEqual(SoundDSP.peakToMeterLevel(0.5), 0.8885, accuracy: 0.001)
        XCTAssertEqual(SoundDSP.peakToMeterLevel(2.0), 1.0)
        XCTAssertEqual(SoundDSP.peakToMeterLevel(.nan), 0)
        XCTAssertEqual(SoundDSP.peakToMeterLevel(-1), 0)
    }

    func testPeakToMeterLevelIsMonotonic() {
        let peaks: [Float] = [0, 0.0001, 0.002, 0.01, 0.05, 0.1, 0.25, 0.5, 0.75, 1]
        let levels = peaks.map(SoundDSP.peakToMeterLevel)
        for index in 1..<levels.count {
            XCTAssertGreaterThanOrEqual(levels[index], levels[index - 1])
        }
    }

    func testSortedAppsOrdersPlayingThenCustomizedThenAlphabetical() {
        let apps = [
            AppAudioEntry(bundleID: "com.example.charlie", pid: 4, appName: "Charlie"),
            AppAudioEntry(bundleID: "com.example.bravo", pid: 3, appName: "Bravo", volume: 1.5),
            AppAudioEntry(bundleID: "com.example.zulu", pid: 1, appName: "Zulu", isPlayingAudio: true),
            AppAudioEntry(bundleID: "com.example.alpha", pid: 2, appName: "alpha", isPlayingAudio: true),
        ]
        let sorted = SoundDSP.sortedApps(apps)
        XCTAssertEqual(sorted.map(\.appName), ["alpha", "Zulu", "Bravo", "Charlie"])
    }

    func testSortedAppsBreaksNameTiesDeterministicallyByBundleID() {
        let apps = [
            AppAudioEntry(bundleID: "com.example.zeta", pid: 1, appName: "Same"),
            AppAudioEntry(bundleID: "com.example.alpha", pid: 2, appName: "Same"),
        ]
        XCTAssertEqual(SoundDSP.sortedApps(apps).map(\.bundleID), ["com.example.alpha", "com.example.zeta"])
        XCTAssertEqual(SoundDSP.sortedApps(apps.reversed()).map(\.bundleID), ["com.example.alpha", "com.example.zeta"])
    }
}

// MARK: - App Mixer smart filter

final class SoundMixerFilterTests: XCTestCase {
    private func entry(
        _ bundleID: String,
        name: String,
        isPrimaryUserApp: Bool,
        playing: Bool = false,
        muted: Bool = false
    ) -> AppAudioEntry {
        AppAudioEntry(
            bundleID: bundleID,
            pid: 1,
            appName: name,
            isPrimaryUserApp: isPrimaryUserApp,
            isMuted: muted,
            isPlayingAudio: playing
        )
    }

    func testClassifierKeepsRegularAppsAndRejectsHelpersAndAgents() {
        XCTAssertTrue(AudioProcessClassifier.isPrimaryUserApp(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            isRegularApplication: true
        ))
        XCTAssertFalse(AudioProcessClassifier.isPrimaryUserApp(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            isRegularApplication: false
        ))
        let helpers: [(bundleID: String, name: String)] = [
            ("com.example.app.helper", "Music"),
            ("com.apple.WindowServer", "GitHub Graphics and Media"),
            ("com.apple.loginwindow", "loginwindow"),
            ("com.apple.PowerChime", "PowerChime"),
            ("com.apple.audio.systemsoundserverd", "systemsoundserverd"),
            ("com.apple.universalaccessd", "universalaccessd"),
            ("com.apple.controlcenter", "Control Center"),
            ("com.apple.CoreSpeech", "CoreSpeech"),
        ]
        for helper in helpers {
            XCTAssertFalse(
                AudioProcessClassifier.isPrimaryUserApp(
                    bundleID: helper.bundleID,
                    appName: helper.name,
                    isRegularApplication: true
                ),
                "\(helper.name) must classify as a background process"
            )
        }
    }

    func testBackgroundProcessesAreHiddenUntilOptedIn() {
        let music = entry("com.example.Music", name: "Music", isPrimaryUserApp: true)
        let chime = entry("com.apple.PowerChime", name: "PowerChime", isPrimaryUserApp: false)

        let hidden = SoundMixerFilter.visibleApps(
            [music, chime],
            showBackgroundProcesses: false,
            showIdleApps: true
        )
        XCTAssertEqual(hidden.map(\.bundleID), ["com.example.Music"])

        let shown = SoundMixerFilter.visibleApps(
            [music, chime],
            showBackgroundProcesses: true,
            showIdleApps: true
        )
        XCTAssertEqual(Set(shown.map(\.bundleID)), ["com.example.Music", "com.apple.PowerChime"])
        XCTAssertEqual(SoundMixerFilter.hiddenBackgroundCount([music, chime]), 1)
    }

    func testCustomizedBackgroundProcessStaysVisible() {
        let tunedHelper = entry("com.example.app.helper", name: "Helper", isPrimaryUserApp: false, muted: true)
        let visible = SoundMixerFilter.visibleApps(
            [tunedHelper],
            showBackgroundProcesses: false,
            showIdleApps: true
        )
        XCTAssertEqual(visible.map(\.bundleID), ["com.example.app.helper"])
        XCTAssertEqual(SoundMixerFilter.hiddenBackgroundCount([tunedHelper]), 0)
    }

    func testIdleFilterStillAppliesToPrimaryApps() {
        let idle = entry("com.example.Idle", name: "Idle", isPrimaryUserApp: true)
        let playing = entry("com.example.Playing", name: "Playing", isPrimaryUserApp: true, playing: true)
        let boostedHelper = AppAudioEntry(
            bundleID: "com.example.app.helper",
            pid: 2,
            appName: "Helper",
            isPrimaryUserApp: false,
            volume: 1.5
        )

        let visible = SoundMixerFilter.visibleApps(
            [idle, playing, boostedHelper],
            showBackgroundProcesses: false,
            showIdleApps: false
        )
        XCTAssertEqual(Set(visible.map(\.bundleID)), ["com.example.Playing", "com.example.app.helper"])
    }
}

// MARK: - Sound configuration

final class SoundConfigTests: XCTestCase {
    func testAppAudioPreferenceClampsVolume() {
        XCTAssertEqual(AppAudioPreference(volume: -1).volume, 0)
        XCTAssertEqual(AppAudioPreference(volume: 9).volume, 2)
        XCTAssertEqual(AppAudioPreference(volume: 1.4).volume, 1.4)
        XCTAssertEqual(AppAudioPreference.default, AppAudioPreference(volume: 1, isMuted: false, outputDeviceUID: nil))
    }

    func testAppAudioPreferenceDecodeClampsAndDefaultsMissingFields() throws {
        let decoded = try JSONDecoder().decode(AppAudioPreference.self, from: Data(#"{"volume":9}"#.utf8))
        XCTAssertEqual(decoded.volume, 2)
        XCTAssertFalse(decoded.isMuted)
        XCTAssertNil(decoded.outputDeviceUID)

        let empty = try JSONDecoder().decode(AppAudioPreference.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .default)
    }

    func testSoundConfigClampsBoostRange() {
        XCTAssertEqual(SoundConfig(maxBoostPercent: 50).maxBoostPercent, 100)
        XCTAssertEqual(SoundConfig(maxBoostPercent: 250).maxBoostPercent, 200)
        XCTAssertEqual(SoundConfig(maxBoostPercent: 150).maxVolumeMultiplier, 1.5)
        XCTAssertEqual(SoundConfig.default.maxBoostPercent, 200)
        XCTAssertTrue(SoundConfig.default.showIdleApps)
        XCTAssertFalse(SoundConfig.default.showBackgroundProcesses)
        XCTAssertTrue(SoundConfig.default.perAppPreferences.isEmpty)
    }

    func testSoundConfigLegacyJSONDefaultsMissingFields() throws {
        let json = Data(#"{"maxBoostPercent":150}"#.utf8)
        let decoded = try JSONDecoder().decode(SoundConfig.self, from: json)
        XCTAssertEqual(decoded.maxBoostPercent, 150)
        XCTAssertTrue(decoded.showIdleApps)
        XCTAssertFalse(decoded.showBackgroundProcesses)
        XCTAssertTrue(decoded.perAppPreferences.isEmpty)
    }

    func testSoundConfigShowBackgroundProcessesRoundTrips() throws {
        let config = SoundConfig(showBackgroundProcesses: true)
        let decoded = try JSONDecoder().decode(SoundConfig.self, from: try JSONEncoder().encode(config))
        XCTAssertTrue(decoded.showBackgroundProcesses)
        XCTAssertEqual(decoded, config)
    }

    func testSoundConfigCodableRoundTrip() throws {
        let config = SoundConfig(
            maxBoostPercent: 150,
            showIdleApps: false,
            showBackgroundProcesses: true,
            perAppPreferences: [
                "com.example.Music": AppAudioPreference(volume: 0.4, isMuted: true, outputDeviceUID: "uid-speakers"),
                "com.example.Calls": AppAudioPreference(volume: 1.8, isMuted: false, outputDeviceUID: nil),
            ]
        )
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(SoundConfig.self, from: data)
        XCTAssertEqual(decoded, config)
    }

    func testSettingsStoreLoadsLegacyFiveSchemaWithoutSoundOrMenuBar() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-sound-legacy-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let legacy = """
        {
          "version": 5,
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "diagnosticsEnabled": true,
          "dockReserveAllDisplays": false
        }
        """
        try Data(legacy.utf8).write(to: fileURL)

        let store = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(store.sound, .default)
        XCTAssertEqual(store.menuBar, .default)
        XCTAssertEqual(store.menuBar.visibleTabs, MenuBarFeatureTab.allCases)
    }

    func testSettingsStorePersistsSoundPreferences() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-sound-persist-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = try SettingsStore(fileURL: fileURL)
        let sound = SoundConfig(
            maxBoostPercent: 180,
            showIdleApps: false,
            perAppPreferences: ["com.example.Music": AppAudioPreference(volume: 1.75)]
        )
        try store.setSound(sound)
        let reloaded = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.sound, sound)
    }

    func testBackupArchiveLegacyDataWithoutSoundAndMenuBarDecodes() throws {
        let archive = BackupArchive(
            appVersion: "1.0.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true
        )
        XCTAssertNil(archive.sound)
        XCTAssertNil(archive.menuBar)

        let decoded = try BackupArchive.decode(from: try archive.encodedJSON())
        XCTAssertNil(decoded.sound)
        XCTAssertNil(decoded.menuBar)
    }

    func testBackupArchiveRoundTripsSoundAndMenuBar() throws {
        let sound = SoundConfig(
            maxBoostPercent: 150,
            showIdleApps: true,
            perAppPreferences: ["com.example.Safari": AppAudioPreference(volume: 0.55, isMuted: true)]
        )
        let menuBar = MenuBarConfig(tabOrder: [.sound, .fastLaunch], enabledTabs: [.sound])
        let archive = BackupArchive(
            appVersion: "1.4.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: true,
            diagnosticsEnabled: false,
            menuBar: menuBar,
            sound: sound
        )
        let decoded = try BackupArchive.decode(from: try archive.encodedJSON())
        XCTAssertEqual(decoded.sound, sound)
        XCTAssertEqual(decoded.menuBar, menuBar)
    }
}

// MARK: - Menu bar configuration

final class MenuBarConfigTests: XCTestCase {
    func testDefaultsEnableEveryTabInDeclarationOrder() {
        let config = MenuBarConfig.default
        XCTAssertEqual(config.tabOrder, MenuBarFeatureTab.allCases)
        XCTAssertEqual(config.enabledTabs, MenuBarFeatureTab.allCases)
        XCTAssertEqual(config.visibleTabs, MenuBarFeatureTab.allCases)
    }

    func testCanonicalizesDuplicatesAndAppendsMissingTabs() {
        let config = MenuBarConfig(
            tabOrder: [.awake, .awake, .ports],
            enabledTabs: [.ports, .ports, .fastLaunch]
        )
        XCTAssertEqual(config.tabOrder, [.awake, .ports, .fastLaunch, .layouts, .sound, .radar, .controls])
        XCTAssertEqual(config.enabledTabs, [.ports, .fastLaunch])
        XCTAssertEqual(config.visibleTabs, [.ports, .fastLaunch])
    }

    func testRefusesToDisableLastEnabledTab() {
        let config = MenuBarConfig(tabOrder: [.sound, .controls], enabledTabs: [.sound])
        XCTAssertEqual(config.settingEnabled(false, for: .sound), config)
        XCTAssertEqual(config.visibleTabs, [.sound])
        XCTAssertTrue(config.settingEnabled(true, for: .controls).isEnabled(.controls))
    }

    func testMovingTabKeepsVisibleTabsConsistent() {
        var config = MenuBarConfig(
            tabOrder: MenuBarFeatureTab.allCases,
            enabledTabs: [.fastLaunch, .sound, .controls]
        )
        XCTAssertEqual(config.visibleTabs, [.fastLaunch, .sound, .controls])

        config = config.moving(tab: .controls, to: 0)
        XCTAssertEqual(config.tabOrder.first, .controls)
        XCTAssertEqual(config.visibleTabs, [.controls, .fastLaunch, .sound])

        config = config.nudging(tab: .sound, by: -1)
        XCTAssertEqual(config.visibleTabs, [.controls, .fastLaunch, .sound])

        config = config.nudging(tab: .fastLaunch, by: 1)
        XCTAssertEqual(config.visibleTabs, [.controls, .fastLaunch, .sound])

        config = config.moving(tab: .sound, to: 99)
        XCTAssertEqual(config.tabOrder.last, .sound)
    }

    func testUpgradingLegacyJSONWithLegacyIconKeyAutoEnablesSound() throws {
        let legacy = """
        {
          "tabOrder": ["fastLaunch", "layouts", "awake", "ports", "controls"],
          "enabledTabs": ["fastLaunch", "layouts", "awake", "ports", "controls"],
          "menuBarIconSymbol": "bolt.fill"
        }
        """
        let config = try JSONDecoder().decode(MenuBarConfig.self, from: Data(legacy.utf8))
        XCTAssertTrue(config.isEnabled(.sound))
        XCTAssertTrue(config.isEnabled(.radar))
        XCTAssertTrue(config.visibleTabs.contains(.sound))
        XCTAssertTrue(config.visibleTabs.contains(.radar))
        XCTAssertEqual(Array(config.visibleTabs.suffix(2)), [.sound, .radar])
    }

    func testLegacyJSONWithoutMenuBarFieldsFallsBackToDefault() throws {
        let config = try JSONDecoder().decode(MenuBarConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(config, .default)
    }

    func testCodableRoundTripKeepsTabCustomizationOnly() throws {
        let config = MenuBarConfig(
            tabOrder: [.sound, .ports, .fastLaunch, .layouts, .awake, .controls],
            enabledTabs: [.sound, .ports]
        )
        let decoded = try JSONDecoder().decode(MenuBarConfig.self, from: try JSONEncoder().encode(config))
        XCTAssertEqual(decoded, config)

        let encoded = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(config)) as? [String: Any]
        XCTAssertNil(encoded?["menuBarIconSymbol"], "the menu bar mark is fixed and must not be persisted")
    }

    func testMenuBarMovingNegativeIndexClampsAndBoundaryNudgingIsNoOp() {
        var config = MenuBarConfig(
            tabOrder: [.fastLaunch, .layouts, .awake, .sound, .ports, .radar, .controls],
            enabledTabs: [.fastLaunch, .sound]
        )
        config = config.moving(tab: .sound, to: -5)
        XCTAssertEqual(config.tabOrder.first, .sound)
        XCTAssertEqual(config.visibleTabs, [.sound, .fastLaunch])

        // Boundary nudges at the first and last indices are no-ops.
        let beforeBoundaryNudge = config
        config = config.nudging(tab: .sound, by: -1)
        XCTAssertEqual(config, beforeBoundaryNudge)
        if let lastTab = config.tabOrder.last {
            config = config.nudging(tab: lastTab, by: 1)
            XCTAssertEqual(config, beforeBoundaryNudge)
        }
    }

    func testSettingsStoreSetMenuBarRoundTripAndNonEmptyFallback() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-menubar-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("settings.json")
        let store = try SettingsStore(fileURL: fileURL)
        try store.setMenuBar(MenuBarConfig(
            tabOrder: [.sound, .fastLaunch, .layouts, .awake, .ports, .controls],
            enabledTabs: []
        ))

        let reloaded = try SettingsStore(fileURL: fileURL)
        // At least one tab remains enabled and custom order persists.
        XCTAssertFalse(reloaded.menuBar.enabledTabs.isEmpty)
        XCTAssertEqual(reloaded.menuBar.tabOrder.first, .sound)
    }

    func testSortedAppsPlacesCustomizedStatesInRankOneAndHandlesNaNMultiplier() {
        let idle = AppAudioEntry(bundleID: "com.test.idle", pid: 10, appName: "ZedIdle")
        let muted = AppAudioEntry(bundleID: "com.test.muted", pid: 11, appName: "MutedApp", isMuted: true)
        let solo = AppAudioEntry(bundleID: "com.test.solo", pid: 12, appName: "SoloApp", isSolo: true)
        let routed = AppAudioEntry(bundleID: "com.test.routed", pid: 13, appName: "RoutedApp", outputDeviceUID: "dac-1")
        let attenuated = AppAudioEntry(bundleID: "com.test.low", pid: 14, appName: "AttenuatedApp", volume: 0.4)
        let playing = AppAudioEntry(bundleID: "com.test.playing", pid: 15, appName: "PlayingApp", isPlayingAudio: true)

        let sorted = SoundDSP.sortedApps([idle, attenuated, routed, solo, muted, playing])
        XCTAssertEqual(sorted.first?.bundleID, "com.test.playing")
        XCTAssertEqual(sorted.last?.bundleID, "com.test.idle")
        XCTAssertEqual(
            Set(sorted.dropFirst().dropLast().map(\.bundleID)),
            ["com.test.muted", "com.test.solo", "com.test.routed", "com.test.low"]
        )

        XCTAssertEqual(
            SoundDSP.effectiveGain(volume: 1.5, isMuted: false, isSoloedByOther: false, maxMultiplier: .nan),
            0.0
        )
        XCTAssertEqual(
            SoundDSP.effectiveGain(volume: 1.5, isMuted: false, isSoloedByOther: false, maxMultiplier: -2.0),
            0.0
        )
    }
}

// MARK: - Sound tap routing & process grouping regression tests

final class SoundRoutingAndGroupingTests: XCTestCase {
    func testDefaultOutputSwitchForcesTapRebuildEvenWhenPreferredIsNil() {
        // Reproduces dual-device bug: app follows Default (preferred == nil),
        // previously tapped onto Bluetooth soundbar, user switches default to MacBook.
        let desired = SoundTapPolicy.resolveActiveOutputUID(
            preferredOutputUID: nil,
            defaultOutputUID: "BuiltInSpeakerDevice",
            availableOutputUIDs: ["BuiltInSpeakerDevice", "88-92-CC-E0-11-7B:output"]
        )
        XCTAssertEqual(desired, "BuiltInSpeakerDevice")

        let shouldRebuild = SoundTapPolicy.needsRebuild(
            existingProcessIDs: [119],
            existingActiveOutputUID: "88-92-CC-E0-11-7B:output",
            existingMode: .mix,
            desiredProcessIDs: [119],
            desiredActiveOutputUID: desired,
            desiredMode: .mix
        )
        XCTAssertTrue(shouldRebuild, "switching default output MUST rebuild a default-following tap onto the new device")
    }

    func testUnchangedDefaultAndProcessSetDoesNotRebuildTap() {
        let shouldRebuild = SoundTapPolicy.needsRebuild(
            existingProcessIDs: [119],
            existingActiveOutputUID: "BuiltInSpeakerDevice",
            existingMode: .mix,
            desiredProcessIDs: [119],
            desiredActiveOutputUID: "BuiltInSpeakerDevice",
            desiredMode: .mix
        )
        XCTAssertFalse(shouldRebuild)
    }

    func testSwitchingBetweenObserveOnlyAndMixModeRebuildsTap() {
        // Observe-only metering uses an unmuted tap (never reroutes hardware audio);
        // changing volume/mute/output switches to .mix (mutedWhenTapped).
        let shouldRebuild = SoundTapPolicy.needsRebuild(
            existingProcessIDs: [119],
            existingActiveOutputUID: "BuiltInSpeakerDevice",
            existingMode: .meterOnly,
            desiredProcessIDs: [119],
            desiredActiveOutputUID: "BuiltInSpeakerDevice",
            desiredMode: .mix
        )
        XCTAssertTrue(shouldRebuild)
    }

    func testDisconnectedPreferredDeviceFallsBackToDefaultAndRebuildsWhenItReturns() {
        let fallback = SoundTapPolicy.resolveActiveOutputUID(
            preferredOutputUID: "soundbar-uid",
            defaultOutputUID: "macbook-uid",
            availableOutputUIDs: ["macbook-uid"]
        )
        XCTAssertEqual(fallback, "macbook-uid")

        let restored = SoundTapPolicy.resolveActiveOutputUID(
            preferredOutputUID: "soundbar-uid",
            defaultOutputUID: "macbook-uid",
            availableOutputUIDs: ["macbook-uid", "soundbar-uid"]
        )
        XCTAssertEqual(restored, "soundbar-uid")
        XCTAssertTrue(SoundTapPolicy.needsRebuild(
            existingProcessIDs: [119],
            existingActiveOutputUID: fallback,
            existingMode: .mix,
            desiredProcessIDs: [119],
            desiredActiveOutputUID: restored,
            desiredMode: .mix
        ))
    }

    func testMasterVolumeZeroAutoMutesAndRaisingAutoUnmutes() {
        // Bluetooth soundbars often stay faintly audible at scalar 0.0 unless hardware mute is asserted.
        XCTAssertEqual(SoundTapPolicy.masterMuteTarget(forVolume: 0.0, currentlyMuted: false), true)
        XCTAssertEqual(SoundTapPolicy.masterMuteTarget(forVolume: 0.004, currentlyMuted: false), true)
        XCTAssertNil(SoundTapPolicy.masterMuteTarget(forVolume: 0.0, currentlyMuted: true))
        XCTAssertEqual(SoundTapPolicy.masterMuteTarget(forVolume: 0.15, currentlyMuted: true), false)
        XCTAssertNil(SoundTapPolicy.masterMuteTarget(forVolume: 0.50, currentlyMuted: false))
    }

    func testHelperProcessesMergeIntoParentAppForCompleteMultiProcessTapping() {
        let runningRegularApps: [String: String] = [
            "com.brave.Browser": "Brave Browser",
            "com.hnc.Discord": "Discord",
        ]

        let braveParent = AudioProcessClassifier.resolveParentApp(
            bundleID: "com.brave.Browser.helper",
            runningRegularApps: runningRegularApps
        )
        XCTAssertEqual(braveParent?.bundleID, "com.brave.Browser")
        XCTAssertEqual(braveParent?.appName, "Brave Browser")

        let discordRenderer = AudioProcessClassifier.resolveParentApp(
            bundleID: "com.hnc.Discord.helper.Renderer",
            runningRegularApps: runningRegularApps
        )
        XCTAssertEqual(discordRenderer?.bundleID, "com.hnc.Discord")
        XCTAssertEqual(discordRenderer?.appName, "Discord")

        // Unrelated system daemons must NOT merge into any user app.
        let chime = AudioProcessClassifier.resolveParentApp(
            bundleID: "com.apple.PowerChime",
            runningRegularApps: runningRegularApps
        )
        XCTAssertNil(chime)
    }

    func testInternalFloewTapAggregateDeviceUIDIsExcludedFromHardwareList() {
        XCTAssertTrue(SoundTapPolicy.isInternalTapDevice(uid: "com.floew.sound.tap.1234-ABCD"))
        XCTAssertFalse(SoundTapPolicy.isInternalTapDevice(uid: "BuiltInSpeakerDevice"))
        XCTAssertFalse(SoundTapPolicy.isInternalTapDevice(uid: "88-92-CC-E0-11-7B:output"))
    }
}
