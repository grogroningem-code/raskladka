import AppKit
import RaskladkaCore

/// Word check backed by the macOS spell checker, which ships English and Russian.
final class SpellWords: WordChecker {
    private var languages: [Layout: String] = [:]

    init() {
        let available = NSSpellChecker.shared.availableLanguages
        for layout in Layout.allCases {
            let code = layout.rawValue
            languages[layout] = available.first { $0 == code }
                ?? available.first { $0.hasPrefix(code + "_") || $0.hasPrefix(code + "-") }
        }
        // The first lookup loads the dictionary; do it now, not on a keystroke.
        _ = isWord("hello", in: .en)
        _ = isWord("привет", in: .ru)
    }

    var missing: [Layout] { Layout.allCases.filter { languages[$0] == nil } }

    func isWord(_ word: String, in layout: Layout) -> Bool {
        guard let lang = languages[layout], !word.isEmpty else { return false }
        // Letters, with a hyphen or apostrophe inside; anything else is not one word.
        guard word.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }) else { return false }
        let range = NSSpellChecker.shared.checkSpelling(
            of: word, startingAt: 0, language: lang, wrap: false,
            inSpellDocumentWithTag: 0, wordCount: nil
        )
        return range.location == NSNotFound
    }

    private var starts: [String: Bool] = [:]

    /// Whether the spell checker can complete `prefix` to a word. A lookup takes
    /// 2-7 ms and runs on a keystroke, so answers are kept: the same beginnings
    /// come up all the time.
    func startsWord(_ prefix: String, in layout: Layout) -> Bool? {
        guard let lang = languages[layout], !prefix.isEmpty else { return nil }
        let key = layout.rawValue + ":" + prefix
        if let known = starts[key] { return known }
        guard let words = NSSpellChecker.shared.completions(
            forPartialWordRange: NSRange(location: 0, length: (prefix as NSString).length),
            in: prefix, language: lang, inSpellDocumentWithTag: 0
        ) else { return nil }
        if starts.count > 20_000 { starts.removeAll(keepingCapacity: true) }
        starts[key] = !words.isEmpty
        return !words.isEmpty
    }
}
