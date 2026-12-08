import XCTest
@testable import FloewCore

// MARK: - Helpers

private func makeTrack(title: String = "Song", artist: String = "Artist") -> NowPlayingTrack {
    NowPlayingTrack(
        title: title,
        artist: artist,
        duration: 200,
        position: 0,
        isPlaying: true,
        source: .spotify
    )
}

private func makeDocument(_ entries: [(TimeInterval, String)]) -> LyricsDocument {
    LyricsDocument(
        cacheKey: "artist__song",
        trackTitle: "Song",
        artist: "Artist",
        provider: .lrclib,
        lines: entries.enumerated().map { index, entry in
            LyricsLine(id: index, startTime: entry.0, text: entry.1)
        }
    )
}

// MARK: - LRC parsing

final class LyricsParserLRCTests: XCTestCase {
    func testParsesMultipleTimestampsMillisecondPrecisionAndOffset() {
        let lrc = """
        [ti:Test Song]
        [ar:Test Artist]
        [offset:+250]
        [00:10.00]First line
        [00:12.500]Second line
        [00:20]Third line
        [00:30.50][00:40.75]Chorus
        """

        let document = LyricsParser.parseLRC(
            lrc,
            cacheKey: "artist__song",
            trackTitle: "Song",
            artist: "Artist",
            provider: .lrclib
        )

        XCTAssertEqual(document.lines.count, 5)
        XCTAssertEqual(document.lines.map(\.text), [
            "First line",
            "Second line",
            "Third line",
            "Chorus",
            "Chorus",
        ])
        assertTimes(document.lines.map(\.startTime), [9.75, 12.25, 19.75, 30.25, 40.5])
        XCTAssertEqual(document.lines.map(\.id), [0, 1, 2, 3, 4])
        XCTAssertEqual(document.provider, .lrclib)
        XCTAssertFalse(document.isEmpty)
    }

    func testNegativeOffsetShiftsLinesLater() {
        let lrc = """
        [offset:-500]
        [00:05.00]Shifted
        """

        let document = LyricsParser.parseLRC(
            lrc,
            cacheKey: "k",
            trackTitle: "T",
            artist: "A",
            provider: .lrclib
        )

        XCTAssertEqual(document.lines.count, 1)
        XCTAssertEqual(document.lines[0].startTime, 5.5, accuracy: 1e-9)
    }

    func testTimestampOnlyMarkerBecomesEndBoundaryButNoLine() {
        let lrc = """
        [00:10.00]Hello
        [00:12.00]
        [00:20.00]World
        """

        let document = LyricsParser.parseLRC(
            lrc,
            cacheKey: "k",
            trackTitle: "T",
            artist: "A",
            provider: .lrclib
        )

        XCTAssertEqual(document.lines.count, 2)
        XCTAssertEqual(document.lines[0].text, "Hello")
        XCTAssertEqual(document.lines[0].endTime ?? -1, 12.0, accuracy: 1e-9)
        XCTAssertNil(document.lines[1].endTime)
    }

    func testSortsOutOfOrderAndIgnoresMetadataAndUntimedLines() {
        let lrc = """
        [00:30.00]Later
        [al:Album]
        [00:10.00]Earlier
        Plain text without timestamp
        [00:20.00]Middle
        """

        let document = LyricsParser.parseLRC(
            lrc,
            cacheKey: "k",
            trackTitle: "T",
            artist: "A",
            provider: .lrclib
        )

        XCTAssertEqual(document.lines.map(\.text), ["Earlier", "Middle", "Later"])
        XCTAssertEqual(document.lines.map(\.id), [0, 1, 2])
        XCTAssertEqual(document.lines.map(\.startTime), [10, 20, 30])
    }

    private func assertTimes(
        _ actual: [TimeInterval],
        _ expected: [TimeInterval],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (index, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(pair.0, pair.1, accuracy: 1e-9, "Mismatch at \(index)", file: file, line: line)
        }
    }
}

// MARK: - YRC parsing

final class LyricsParserYRCTests: XCTestCase {
    func testParsesWordLevelTimings() {
        let yrc = """
        [ti:YRC Song]
        [1000,2000](1000,200,0)Hel(1200,300,0)lo (1500,500,0)world
        [5000,1000](5000,400,0)Bye
        """

        let document = LyricsParser.parseYRC(
            yrc,
            cacheKey: "artist__song",
            trackTitle: "Song",
            artist: "Artist"
        )

        XCTAssertEqual(document.provider, .netease)
        XCTAssertEqual(document.lines.count, 2)

        let first = document.lines[0]
        XCTAssertEqual(first.startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(first.endTime ?? -1, 3.0, accuracy: 1e-9)
        XCTAssertEqual(first.text, "Hello world")
        XCTAssertEqual(first.words.count, 3)
        XCTAssertEqual(first.words.map(\.text), ["Hel", "lo ", "world"])
        XCTAssertEqual(first.words.map(\.startTime), [1.0, 1.2, 1.5])
        XCTAssertEqual(first.words.map(\.duration), [0.2, 0.3, 0.5])
        XCTAssertTrue(first.hasWordTimings)

        let second = document.lines[1]
        XCTAssertEqual(second.startTime, 5.0, accuracy: 1e-9)
        XCTAssertEqual(second.endTime ?? -1, 6.0, accuracy: 1e-9)
        XCTAssertEqual(second.text, "Bye")
    }
}

// MARK: - Display mode resolution

final class LyricsDisplayModeResolverTests: XCTestCase {
    private let track = makeTrack()

    func testNilTrackIsIdle() {
        let mode = LyricsParser.resolveDisplayMode(
            document: makeDocument([(0, "Line")]),
            track: nil,
            at: 0
        )
        XCTAssertEqual(mode, .idle)
    }

    func testMissingOrEmptyDocumentIsTrackOnly() {
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: nil, track: track, at: 0),
            .trackOnly(title: "Song", artist: "Artist")
        )
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: makeDocument([]), track: track, at: 0),
            .trackOnly(title: "Song", artist: "Artist")
        )
    }

    func testActiveLineLinearSweep() {
        let document = makeDocument([(0, "Alpha"), (10, "Beta")])

        let mode = LyricsParser.resolveDisplayMode(document: document, track: track, at: 5)
        XCTAssertEqual(
            mode,
            .line(text: "Alpha", progress: 0.5, words: [], currentTime: 5)
        )

        let next = LyricsParser.resolveDisplayMode(document: document, track: track, at: 10)
        XCTAssertEqual(
            next,
            .line(text: "Beta", progress: 0, words: [], currentTime: 10)
        )
    }

    func testWordTimedSweepProgress() {
        let words = [
            LyricsWord(startTime: 0, duration: 2, text: "aa"),
            LyricsWord(startTime: 2, duration: 2, text: "bb"),
        ]
        let document = LyricsDocument(
            cacheKey: "k",
            trackTitle: "Song",
            artist: "Artist",
            provider: .lrclib,
            lines: [
                LyricsLine(id: 0, startTime: 0, text: "aabb", words: words),
                LyricsLine(id: 1, startTime: 10, text: "Next"),
            ]
        )

        let mode = LyricsParser.resolveDisplayMode(document: document, track: track, at: 3)
        guard case let .line(text, progress, resolvedWords, currentTime) = mode else {
            return XCTFail("Expected line mode, got \(mode)")
        }
        XCTAssertEqual(text, "aabb")
        XCTAssertEqual(progress, 0.75, accuracy: 1e-9)
        XCTAssertEqual(resolvedWords, words)
        XCTAssertEqual(currentTime, 3)
    }

    func testIntroInstrumentalShowsUpNext() {
        let document = makeDocument([(10, "Intro")])

        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 0),
            .instrumental(upNext: "Intro")
        )
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(
                document: document,
                track: track,
                at: 0,
                showInstrumentalUpNext: false
            ),
            .instrumental(upNext: nil)
        )
    }

    func testPreRollWithinThresholdIsLineAtZero() {
        let document = makeDocument([(10, "Intro")])

        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 9),
            .line(text: "Intro", progress: 0, words: [], currentTime: 9)
        )
    }

    func testMidSongInstrumentalBreakShowsNextLine() {
        let document = makeDocument([(0, "A"), (20, "B")])

        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 10),
            .instrumental(upNext: "B")
        )
    }

    func testMidSongInstrumentalNeverRevertsToPreviousLineBeforeNextStarts() {
        let document = makeDocument([(0, "A"), (20, "B")])

        // 1 second before "B" starts, must stay on instrumental Up next — never revert to "A".
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 19.0),
            .instrumental(upNext: "B")
        )
    }

    func testNormalSlowBalladLineDoesNotCutEarlyToUpNext() {
        let document = makeDocument([(10, "Slow ballad line"), (17.5, "Next line")])

        let mode = LyricsParser.resolveDisplayMode(document: document, track: track, at: 14.5)
        if case let .line(text, _, _, _) = mode {
            XCTAssertEqual(text, "Slow ballad line")
        } else {
            XCTFail("Expected active line to stay visible during a 7.5s ballad line, got \(mode)")
        }
    }

    func testTimingOffsetPositiveAndNegative() {
        let document = makeDocument([(10, "Ten")])

        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 0, timingOffset: 10),
            .line(text: "Ten", progress: 0, words: [], currentTime: 10)
        )
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: 20, timingOffset: -15),
            .instrumental(upNext: "Ten")
        )
    }

    func testClampsNegativeTimeToZero() {
        let document = makeDocument([(1, "First")])

        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: -10),
            .line(text: "First", progress: 0, words: [], currentTime: 0)
        )
        XCTAssertEqual(
            LyricsParser.resolveDisplayMode(document: document, track: track, at: -10, timingOffset: 2),
            .line(text: "First", progress: 0, words: [], currentTime: 0)
        )
    }

    func testRomanizationFlagAppliesToDisplayedText() {
        let document = makeDocument([(0, "こんにちは")])

        guard case let .line(raw, _, _, _) = LyricsParser.resolveDisplayMode(
            document: document,
            track: track,
            at: 0
        ) else {
            return XCTFail("Expected line mode")
        }
        XCTAssertEqual(raw, "こんにちは")

        guard case let .line(romanized, _, _, _) = LyricsParser.resolveDisplayMode(
            document: document,
            track: track,
            at: 0,
            enableRomanization: true
        ) else {
            return XCTFail("Expected line mode")
        }
        XCTAssertNotEqual(romanized, "こんにちは")
        XCTAssertTrue(romanized.unicodeScalars.allSatisfy(\.isASCII))
    }
}

// MARK: - Romanizer

final class LyricsRomanizerTests: XCTestCase {
    func testLatinPassthroughIsUnchanged() {
        let text = "Hello, world! 123 — déjà vu"
        XCTAssertEqual(LyricsRomanizer.romanizeIfNeeded(text), text)
    }

    func testJapaneseRomanizationIsLatin() {
        let result = LyricsRomanizer.romanizeIfNeeded("こんにちは")
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(result.unicodeScalars.allSatisfy(\.isASCII))
        XCTAssertTrue(result.lowercased().contains("nichi"))
    }

    func testKoreanRomanizationIsLatin() {
        let result = LyricsRomanizer.romanizeIfNeeded("안녕하세요")
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(result.unicodeScalars.allSatisfy(\.isASCII))
        XCTAssertTrue(result.lowercased().contains("annyeong"))
    }

    func testChineseRomanizationIsLatin() {
        let result = LyricsRomanizer.romanizeIfNeeded("你好世界")
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(result.unicodeScalars.allSatisfy(\.isASCII))
        XCTAssertTrue(result.lowercased().contains("ni hao"))
    }
}

// MARK: - Disk cache

final class LyricsDiskCacheTests: XCTestCase {
    private var directoryURL: URL!

    override func setUp() {
        super.setUp()
        directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("FloewLyricsCacheTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directoryURL)
        super.tearDown()
    }

    func testSaveLoadRoundTripStatsAndClear() {
        let cache = LyricsDiskCache(directoryURL: directoryURL)
        let document = LyricsDocument(
            cacheKey: "artist__song",
            trackTitle: "Song",
            artist: "Artist",
            provider: .lrclib,
            lines: [
                LyricsLine(id: 0, startTime: 1.5, text: "First"),
                LyricsLine(id: 1, startTime: 4.25, endTime: 6, text: "Second"),
            ],
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        cache.save(document)
        let loaded = cache.load(cacheKey: "artist__song")
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.lines, document.lines)
        XCTAssertEqual(loaded?.cacheKey, document.cacheKey)
        XCTAssertEqual(loaded?.provider, .lrclib)
        XCTAssertEqual(loaded?.fetchedAt.timeIntervalSince1970 ?? 0, 1_700_000_000, accuracy: 0.001)

        let stats = cache.stats()
        XCTAssertEqual(stats.count, 1)
        XCTAssertGreaterThan(stats.totalBytes, 0)

        cache.clearAll()
        XCTAssertEqual(cache.stats().count, 0)
        XCTAssertEqual(cache.stats().totalBytes, 0)
        XCTAssertNil(cache.load(cacheKey: "artist__song"))
    }

    func testUnknownKeyReturnsNil() {
        let cache = LyricsDiskCache(directoryURL: directoryURL)
        XCTAssertNil(cache.load(cacheKey: "missing"))
    }
}

// MARK: - Config

final class LyricsBarConfigTests: XCTestCase {
    func testDefaultValues() {
        let config = LyricsBarConfig.default
        XCTAssertEqual(config.hoverMode, .cursorSpotlight)
        XCTAssertTrue(config.enableThreeFingerMenuBarTap)
        XCTAssertTrue(config.showInstrumentalUpNext)
        XCTAssertTrue(config.enableRomanization)
    }

    func testCodableRoundTrip() throws {
        let original = LyricsBarConfig(
            theme: .oledPitch,
            hoverMode: .hideEntireBar,
            spotlightRadius: 100,
            pillOpacity: 0.8,
            fontSize: 14,
            visualizerStyle: .wave,
            showProgressHairline: false,
            showTrackTitle: false,
            showInstrumentalUpNext: false,
            enableThreeFingerMenuBarTap: false,
            autoHideWhenPaused: true,
            enableRomanization: false,
            enableBrowserSources: false
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(LyricsBarConfig.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
