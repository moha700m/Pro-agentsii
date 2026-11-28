import Foundation

enum Lang: String, Codable, CaseIterable, Identifiable {
    case ar, en
    var id: String { rawValue }
    var title: String { self == .ar ? "العربية" : "English" }
}

/// Current UI language. The root view is rebuilt (`.id(lang)`) whenever it changes,
/// so a plain global is enough and keeps `tr` callable from any context.
var currentLang: Lang = .ar

/// Pick the Arabic (Saudi) or English string for the current UI language.
func tr(_ ar: String, _ en: String) -> String {
    currentLang == .en ? en : ar
}

extension String {
    /// True when the first strong character is Arabic/Hebrew (used to orient mixed-language bubbles).
    var startsRTL: Bool {
        for scalar in unicodeScalars {
            let v = scalar.value
            if (0x0590...0x08FF).contains(v) || (0xFB1D...0xFEFC).contains(v) { return true }
            if CharacterSet.letters.contains(scalar) { return false }
        }
        return currentLang == .ar
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
