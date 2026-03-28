import Foundation

extension StudyCard {
    private func firstString(namedOneOf candidates: [String]) -> String? {
        let mirror = Mirror(reflecting: self)
        for child in mirror.children {
            if let label = child.label,
               candidates.contains(label),
               let s = child.value as? String,
               !s.isEmpty {
                return s
            }
        }
        return nil
    }

    /// Main phrase (e.g., Spanish).
    var primaryText: String {
        firstString(namedOneOf: ["targetPhrase", "prompt", "phrase", "front", "spanish", "text"]) ?? ""
    }

    /// Hint or translation (e.g., English).
    var hintText: String? {
        firstString(namedOneOf: ["translation", "english", "back", "hint"])
    }
}
