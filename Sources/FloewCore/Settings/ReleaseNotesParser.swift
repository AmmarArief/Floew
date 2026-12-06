import Foundation

/// Structured representation of a GitHub Release markdown body for the
/// in-app "What's New" update modal.
public struct ParsedReleaseNotes: Equatable, Sendable {
    public struct Section: Equatable, Identifiable, Sendable {
        public enum Kind: Equatable, Sendable {
            case added
            case changed
            case fixed
            case other
        }

        public let id: String
        public let title: String
        public let kind: Kind
        public let items: [String]

        public init(title: String, kind: Kind, items: [String]) {
            self.id = "\(title)-\(items.count)"
            self.title = title
            self.kind = kind
            self.items = items
        }
    }

    public let summary: String?
    public let sections: [Section]

    public var isEmpty: Bool {
        (summary == nil || summary?.isEmpty == true) && sections.isEmpty
    }

    public init(summary: String?, sections: [Section]) {
        self.summary = summary
        self.sections = sections
    }
}

/// Lightweight parser turning GitHub Release markdown notes (`## Summary`,
/// `## Added`, `## Changed`, `## Fixed`, or plain paragraphs & bullet lists)
/// into structured `ParsedReleaseNotes`.
public enum ReleaseNotesParser {
    public static func parse(markdown: String?) -> ParsedReleaseNotes {
        guard let markdown else {
            return ParsedReleaseNotes(summary: nil, sections: [])
        }
        let rawLines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        var summaryLines: [String] = []
        var sections: [ParsedReleaseNotes.Section] = []

        var inSummarySection = false
        var currentHeading: String?
        var currentKind: ParsedReleaseNotes.Section.Kind = .other
        var currentItems: [String] = []

        func flushSection() {
            guard !currentItems.isEmpty else { return }
            let title = currentHeading ?? "HIGHLIGHTS"
            sections.append(.init(title: title, kind: currentKind, items: currentItems))
            currentItems = []
        }

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // Markdown heading (# / ## / ###)
            if trimmed.hasPrefix("#") {
                let headingText = trimmed
                    .drop(while: { $0 == "#" })
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !headingText.isEmpty else { continue }

                flushSection()
                let normalized = headingText.lowercased()
                if normalized == "summary" || normalized == "overview" || normalized == "ringkasan" {
                    inSummarySection = true
                    currentHeading = nil
                } else {
                    inSummarySection = false
                    currentHeading = headingText.uppercased()
                    currentKind = classify(heading: normalized)
                }
                continue
            }

            // Bullet line (- / * / •)
            if let bulletText = stripBulletPrefix(trimmed) {
                inSummarySection = false
                if currentHeading == nil {
                    currentHeading = "HIGHLIGHTS"
                    currentKind = .other
                }
                currentItems.append(cleanInlineMarkdown(bulletText))
                continue
            }

            // Plain text line
            let cleaned = cleanInlineMarkdown(trimmed)
            if inSummarySection || (currentHeading == nil && sections.isEmpty && currentItems.isEmpty) {
                summaryLines.append(cleaned)
            } else {
                currentItems.append(cleaned)
            }
        }

        flushSection()

        let summary = summaryLines.isEmpty ? nil : summaryLines.joined(separator: " ")
        return ParsedReleaseNotes(summary: summary, sections: sections)
    }

    private static func classify(heading: String) -> ParsedReleaseNotes.Section.Kind {
        if heading.contains("add") || heading.contains("new") || heading.contains("feature") || heading.contains("tambah") {
            return .added
        }
        if heading.contains("fix") || heading.contains("bug") || heading.contains("perbaik") {
            return .fixed
        }
        if heading.contains("chang") || heading.contains("improv") || heading.contains("updat") || heading.contains("ubah") {
            return .changed
        }
        return .other
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        for prefix in ["- ", "* ", "• ", "+ "] {
            if line.hasPrefix(prefix) {
                let rest = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                return rest.isEmpty ? nil : rest
            }
        }
        return nil
    }

    private static func cleanInlineMarkdown(_ text: String) -> String {
        text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
    }
}
