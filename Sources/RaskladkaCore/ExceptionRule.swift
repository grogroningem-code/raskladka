/// A word, or a family of words, that is never converted automatically, or,
/// with `convert`, always converted. Matched against the word as typed,
/// letters only, ignoring case.
public struct ExceptionRule: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case exact, prefix, suffix, contains
    }

    public var kind: Kind
    public var text: String
    /// false: never switch words that match. true: always switch them.
    public var convert: Bool

    public init(_ kind: Kind, _ text: String, convert: Bool = false) {
        self.kind = kind
        self.text = text.lowercased()
        self.convert = convert
    }

    public func matches(_ word: String) -> Bool {
        guard !text.isEmpty else { return false }
        let w = word.lowercased()
        switch kind {
        case .exact: return w == text
        case .prefix: return w.hasPrefix(text)
        case .suffix: return w.hasSuffix(text)
        case .contains: return w.contains(text)
        }
    }

    /// Stored as "prefix:ghb", or "+prefix:ghb" to always switch. A bare word
    /// (the old learned-words list) is exact.
    public var encoded: String { "\(convert ? "+" : "")\(kind.rawValue):\(text)" }

    public init?(encoded: String) {
        let convert = encoded.hasPrefix("+")
        let body = convert ? String(encoded.dropFirst()) : encoded
        if let colon = body.firstIndex(of: ":"),
           let kind = Kind(rawValue: String(body[..<colon])) {
            self.init(kind, String(body[body.index(after: colon)...]), convert: convert)
        } else {
            self.init(.exact, body, convert: convert)
        }
        if text.isEmpty { return nil }
    }
}

/// Raised when the user has put back the same automatic conversion twice
/// (offer a "never switch" rule), or switched the same word by hand twice
/// (`convert`: offer an "always switch" rule).
public struct RuleSuggestion: Equatable, Sendable {
    /// The word as typed, which the rule is matched against ("ghbdtn").
    public var typed: String
    /// What the engine kept turning it into ("привет").
    public var converted: String
    public var layout: Layout
    public var convert: Bool

    public init(typed: String, converted: String, layout: Layout, convert: Bool = false) {
        self.typed = typed
        self.converted = converted
        self.layout = layout
        self.convert = convert
    }
}
