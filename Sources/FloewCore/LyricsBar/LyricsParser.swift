import Foundation

/// Pure, deterministic LRC + NetEase YRC lyrics parser and display-mode resolver.
///
/// Parsing has no side effects and no I/O, so the same inputs always produce the
/// same `LyricsDocument`. Timestamps are clamped at zero and lines are ordered
/// chronologically by the document initializer.
public enum LyricsParser {

    // MARK: - Regular expressions

    private static let lrcTimestampRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )

    private static let lrcMetadataRegex = try! NSRegularExpression(
        pattern: #"(?i)\[(ar|ti|al|by|offset|re|ve|length|tool|encoding|au|sign|total|kana):[^\]]*\]"#
    )

    private static let lrcOffsetRegex = try! NSRegularExpression(
        pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#
    )

    private static let yrcHeaderRegex = try! NSRegularExpression(
        pattern: #"^\[(\d+),(\d+)\]"#
    )

    // MARK: - LRC

    /// Parses standard LRC text, including multiple timestamps per line,
    /// 1–3 fractional digits, metadata tags and `[offset:±ms]`.
    ///
    /// A positive offset advances every line (timestamps are reduced), which is
    /// the usual LRC meaning: the lyrics should appear sooner.
    public static func parseLRC(
        _ lrc: String,
        cacheKey: String,
        trackTitle: String,
        artist: String,
        provider: LyricsSourceProvider
    ) -> LyricsDocument {
        let offset = lrcOffsetSeconds(in: lrc)
        var entries: [(time: TimeInterval, text: String, order: Int)] = []
        var markerTimes: [TimeInterval] = []
        var order = 0

        for rawLine in lrc.components(separatedBy: .newlines) {
            let line = stripMetadata(from: rawLine)
            let fullRange = NSRange(location: 0, length: (line as NSString).length)
            let timestampMatches = lrcTimestampRegex.matches(in: line, range: fullRange)
            guard !timestampMatches.isEmpty else { continue }

            var text = line
            for match in timestampMatches.reversed() {
                guard let range = Range(match.range, in: text) else { continue }
                text.removeSubrange(range)
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)

            let times = timestampMatches.compactMap { match -> TimeInterval? in
                guard let parsed = parseTimestamp(match, in: line) else { return nil }
                return max(0, parsed - offset)
            }

            if text.isEmpty {
                markerTimes.append(contentsOf: times)
            } else {
                for time in times {
                    entries.append((time, text, order))
                    order += 1
                }
            }
        }

        entries.sort { lhs, rhs in
            if lhs.time == rhs.time { return lhs.order < rhs.order }
            return lhs.time < rhs.time
        }

        let markers = markerTimes.sorted()
        var lines: [LyricsLine] = []
        lines.reserveCapacity(entries.count)

        for (index, entry) in entries.enumerated() {
            let nextStart = index + 1 < entries.count ? entries[index + 1].time : nil
            let boundary = markers.first { marker in
                marker > entry.time && (nextStart == nil || marker < nextStart!)
            }
            lines.append(
                LyricsLine(
                    id: index,
                    startTime: entry.time,
                    endTime: boundary,
                    text: entry.text
                )
            )
        }

        return LyricsDocument(
            cacheKey: cacheKey,
            trackTitle: trackTitle,
            artist: artist,
            provider: provider,
            lines: lines
        )
    }

    // MARK: - YRC

    /// Parses NetEase word-level YRC lines of the form
    /// `[lineStartMs,lineDurationMs](wordStartMs,wordDurationMs,0)word...`.
    public static func parseYRC(
        _ yrc: String,
        cacheKey: String,
        trackTitle: String,
        artist: String,
        provider: LyricsSourceProvider = .netease
    ) -> LyricsDocument {
        var parsed: [(start: TimeInterval, end: TimeInterval?, text: String, words: [LyricsWord])] = []

        for rawLine in yrc.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let fullRange = NSRange(location: 0, length: (line as NSString).length)
            guard
                let header = yrcHeaderRegex.firstMatch(in: line, range: fullRange),
                let headerRange = Range(header.range, in: line),
                let startMs = integerGroup(header, 1, in: line),
                let durationMs = integerGroup(header, 2, in: line)
            else { continue }

            let body = String(line[headerRange.upperBound...])
            let tokens = parseYRCBody(body)
            let joined = tokens.words.map(\.text).joined()
            let text = (joined.isEmpty ? tokens.plainText : joined)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            let start = TimeInterval(startMs) / 1000
            let duration = TimeInterval(durationMs) / 1000
            parsed.append((
                start: start,
                end: duration > 0 ? start + duration : nil,
                text: text,
                words: tokens.words
            ))
        }

        parsed.sort { $0.start < $1.start }

        let lines = parsed.enumerated().map { index, entry in
            LyricsLine(
                id: index,
                startTime: entry.start,
                endTime: entry.end,
                text: entry.text,
                words: entry.words
            )
        }

        return LyricsDocument(
            cacheKey: cacheKey,
            trackTitle: trackTitle,
            artist: artist,
            provider: provider,
            lines: lines
        )
    }

    // MARK: - Display mode

    /// Resolves the state of the lyrics bar for a playback position.
    ///
    /// `timingOffset` is applied additive before clamping to zero, so a negative
    /// offset can hold an earlier line on screen. Romanization only affects the
    /// rendered line / up-next strings, never the stored document.
    public static func resolveDisplayMode(
        document: LyricsDocument?,
        track: NowPlayingTrack?,
        at time: TimeInterval,
        timingOffset: TimeInterval = 0,
        showInstrumentalUpNext: Bool = true,
        enableRomanization: Bool = false
    ) -> LyricsDisplayMode {
        guard let track else { return .idle }
        guard let document, !document.isEmpty, let first = document.lines.first else {
            return .trackOnly(title: track.title, artist: track.artist)
        }

        let t = max(0, time + timingOffset)
        let lines = document.lines

        func format(_ text: String) -> String {
            formattedText(text, romanize: enableRomanization)
        }

        if t < first.startTime {
            let gap = first.startTime - t
            if gap > 1.5 {
                return .instrumental(upNext: showInstrumentalUpNext ? format(first.text) : nil)
            }
            return .line(
                text: format(first.text),
                progress: 0,
                words: first.words,
                currentTime: t
            )
        }

        let activeIndex = lastLineIndex(at: t, in: lines)
        let line = lines[activeIndex]
        let next = activeIndex + 1 < lines.count ? lines[activeIndex + 1] : nil

        // Mid-song instrumental break:
        // - If `line.endTime` is explicitly known (YRC or LRC empty end marker),
        //   only enter instrumental when there is at least a 4s silent gap to `next`.
        // - If `line.endTime` is nil (plain LRC), only treat gaps >= 10s between
        //   line starts as an instrumental break after 6.5s so slow ballad lines
        //   never get cut short.
        // - Once in `.instrumental`, stay there until `next.startTime` so the UI
        //   never flickers back to the previous lyric line.
        var isLongInstrumentalGap = false
        if let next, showInstrumentalUpNext {
            if let explicitEnd = line.endTime {
                if (next.startTime - explicitEnd) >= 4.0 {
                    isLongInstrumentalGap = true
                    if t >= explicitEnd {
                        return .instrumental(upNext: format(next.text))
                    }
                }
            } else if (next.startTime - line.startTime) > 10.0 {
                isLongInstrumentalGap = true
                let estimatedEnd = line.startTime + 6.5
                if t >= estimatedEnd {
                    return .instrumental(upNext: format(next.text))
                }
            }
        }

        let effectiveEnd: TimeInterval
        if let explicitEnd = line.endTime {
            effectiveEnd = explicitEnd
        } else if isLongInstrumentalGap {
            effectiveEnd = line.startTime + 6.5
        } else if let next {
            effectiveEnd = next.startTime
        } else {
            effectiveEnd = line.startTime + 5.0
        }

        let progress: Double
        if line.hasWordTimings {
            progress = wordSweepProgress(line.words, at: t, lineEnd: effectiveEnd)
        } else {
            progress = linearProgress(at: t, start: line.startTime, end: effectiveEnd)
        }

        return .line(
            text: format(line.text),
            progress: progress,
            words: line.words,
            currentTime: t
        )
    }

    // MARK: - Text formatting

    static func formattedText(_ text: String, romanize: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return romanize ? LyricsRomanizer.romanizeIfNeeded(trimmed) : trimmed
    }

    // MARK: - Sweep math

    private static func linearProgress(at t: TimeInterval, start: TimeInterval, end: TimeInterval) -> Double {
        guard end > start else { return t >= start ? 1 : 0 }
        return min(max((t - start) / (end - start), 0), 1)
    }

    /// Character-weighted karaoke sweep across the line's word timings.
    private static func wordSweepProgress(
        _ words: [LyricsWord],
        at t: TimeInterval,
        lineEnd: TimeInterval
    ) -> Double {
        guard !words.isEmpty else { return 0 }
        guard t > words[0].startTime else { return 0 }
        if t >= lineEnd { return 1 }

        var totalWeight = 0.0
        var completedWeight = 0.0
        var insideWord = false

        for word in words {
            let weight = max(1.0, Double(word.text.count))
            totalWeight += weight
            if insideWord { continue }

            if t >= word.endTime {
                completedWeight += weight
            } else if t > word.startTime {
                let fraction = word.duration > 0
                    ? (t - word.startTime) / word.duration
                    : 1
                completedWeight += weight * min(max(fraction, 0), 1)
                insideWord = true
            } else {
                insideWord = true
            }
        }

        guard totalWeight > 0 else { return 0 }
        return min(max(completedWeight / totalWeight, 0), 1)
    }

    // MARK: - LRC helpers

    private static func lrcOffsetSeconds(in lrc: String) -> TimeInterval {
        let fullRange = NSRange(location: 0, length: (lrc as NSString).length)
        guard let match = lrcOffsetRegex.firstMatch(in: lrc, range: fullRange),
              let ms = integerGroup(match, 1, in: lrc) else { return 0 }
        return TimeInterval(ms) / 1000
    }

    private static func stripMetadata(from line: String) -> String {
        let fullRange = NSRange(location: 0, length: (line as NSString).length)
        return lrcMetadataRegex.stringByReplacingMatches(in: line, range: fullRange, withTemplate: "")
    }

    private static func parseTimestamp(_ match: NSTextCheckingResult, in line: String) -> TimeInterval? {
        guard
            let minutes = integerGroup(match, 1, in: line),
            let seconds = integerGroup(match, 2, in: line)
        else { return nil }

        var fraction = 0.0
        if let digits = stringGroup(match, 3, in: line), !digits.isEmpty {
            fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
        }
        return TimeInterval(minutes * 60 + seconds) + fraction
    }

    private static func integerGroup(
        _ match: NSTextCheckingResult,
        _ index: Int,
        in string: String
    ) -> Int? {
        guard let value = stringGroup(match, index, in: string) else { return nil }
        return Int(value)
    }

    private static func stringGroup(
        _ match: NSTextCheckingResult,
        _ index: Int,
        in string: String
    ) -> String? {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: string) else { return nil }
        return String(string[swiftRange])
    }

    // MARK: - Binary search

    private static func lastLineIndex(at t: TimeInterval, in lines: [LyricsLine]) -> Int {
        var low = 0
        var high = lines.count - 1
        var result = 0
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].startTime <= t {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    // MARK: - YRC body

    private static func parseYRCBody(_ body: String) -> (words: [LyricsWord], plainText: String) {
        var words: [LyricsWord] = []
        var plainText = ""
        var index = body.startIndex

        while index < body.endIndex {
            if body[index] == "(" {
                guard let close = body[index...].firstIndex(of: ")") else { break }
                let metaStart = body.index(after: index)
                let parts = body[metaStart..<close].split(separator: ",")
                let startMs = parts.count > 0 ? Int(parts[0]) : nil
                let durationMs = parts.count > 1 ? Int(parts[1]) : 0

                var textEnd = body.index(after: close)
                while textEnd < body.endIndex, body[textEnd] != "(" {
                    textEnd = body.index(after: textEnd)
                }
                let text = String(body[body.index(after: close)..<textEnd])

                if let startMs {
                    words.append(
                        LyricsWord(
                            startTime: TimeInterval(startMs) / 1000,
                            duration: TimeInterval(durationMs ?? 0) / 1000,
                            text: text
                        )
                    )
                }
                index = textEnd
            } else {
                let nextOpen = body[index...].firstIndex(of: "(") ?? body.endIndex
                plainText += body[index..<nextOpen]
                index = nextOpen
            }
        }

        return (words, plainText)
    }
}
