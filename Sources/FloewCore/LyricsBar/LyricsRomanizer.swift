import Foundation

/// Converts CJK lyric text to readable Latin romanization using ICU's
/// transliteration transforms. Pure Latin text is returned untouched.
public enum LyricsRomanizer {

    /// Returns `text` unchanged unless it contains Japanese, Korean or Chinese
    /// characters, in which case it is transliterated to Latin with combining
    /// marks stripped (e.g. "こんにちは" -> "konnichiha", "안녕하세요" ->
    /// "annyeonghaseyo", "你好" -> "ni hao").
    public static func romanizeIfNeeded(_ text: String) -> String {
        guard needsRomanization(text) else { return text }

        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)

        let romanized = (mutable as String).trimmingCharacters(in: .whitespacesAndNewlines)
        return romanized.isEmpty ? text : romanized
    }

    /// Detects Hiragana, Katakana, Hangul (syllables, Jamo and compatibility
    /// Jamo) and CJK ideographs (unified, extension A and compatibility).
    static func needsRomanization(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x1100...0x11FF,   // Hangul Jamo
                 0x3040...0x30FF,   // Hiragana + Katakana
                 0x3130...0x318F,   // Hangul compatibility Jamo
                 0x3400...0x4DBF,   // CJK Unified Ideographs Extension A
                 0x4E00...0x9FFF,   // CJK Unified Ideographs
                 0xAC00...0xD7AF,   // Hangul syllables
                 0xF900...0xFAFF:   // CJK Compatibility Ideographs
                return true
            default:
                continue
            }
        }
        return false
    }
}
