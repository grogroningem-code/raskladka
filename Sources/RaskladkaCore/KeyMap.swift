/// The two layouts the app switches between.
public enum Layout: String, Sendable, CaseIterable {
    case en, ru
    public var other: Layout { self == .en ? .ru : .en }
}

/// One physical key press, remembered by key position rather than by character,
/// so the same press can be re-read in the other layout.
public struct Stroke: Equatable, Sendable {
    public var code: UInt16
    public var shift: Bool
    public var caps: Bool
    /// The layout this press is currently shown in on screen.
    public var layout: Layout

    public init(code: UInt16, shift: Bool, caps: Bool, layout: Layout) {
        self.code = code
        self.shift = shift
        self.caps = caps
        self.layout = layout
    }

    public var flipped: Stroke {
        var s = self
        s.layout = layout.other
        return s
    }
}

/// Key code -> character, for each layout. Built by the app from the installed
/// keyboard layouts (UCKeyTranslate), and by hand in the tests.
public struct KeyMap: Sendable {
    public struct Entry: Sendable, Equatable {
        public var plain: Character?
        public var shifted: Character?
        public init(plain: Character?, shifted: Character?) {
            self.plain = plain
            self.shifted = shifted
        }
    }

    private var tables: [Layout: [UInt16: Entry]]

    public init(_ tables: [Layout: [UInt16: Entry]] = [:]) {
        self.tables = tables
    }

    public mutating func set(_ layout: Layout, _ table: [UInt16: Entry]) {
        tables[layout] = table
    }

    public func has(_ layout: Layout) -> Bool { !(tables[layout]?.isEmpty ?? true) }

    /// The character a press produces in its layout. macOS Caps Lock upper-cases
    /// letters and leaves digits and punctuation alone; with Shift it stays upper case.
    public func char(_ s: Stroke) -> Character? {
        guard let e = tables[s.layout]?[s.code] else { return nil }
        if s.shift { return e.shifted }
        guard let p = e.plain else { return nil }
        if s.caps, p.isLetter {
            let u = p.uppercased()
            return u.count == 1 ? Character(u) : p
        }
        return p
    }

    /// The key presses that type `text` in `layout`; nil if some character has no key.
    public func strokes(_ text: String, in layout: Layout) -> [Stroke]? {
        // Lowest key code first, so "." is the main key and not the keypad's.
        let keys = (tables[layout] ?? [:]).sorted { $0.key < $1.key }
        var out: [Stroke] = []
        for ch in text {
            guard let shift = [false, true].first(where: { s in
                keys.contains { (s ? $0.value.shifted : $0.value.plain) == ch }
            }), let k = keys.first(where: { (shift ? $0.value.shifted : $0.value.plain) == ch }) else { return nil }
            out.append(Stroke(code: k.key, shift: shift, caps: false, layout: layout))
        }
        return out
    }

    public func text<S: Sequence>(_ strokes: S) -> String? where S.Element == Stroke {
        var out = ""
        for s in strokes {
            guard let c = char(s) else { return nil }
            out.append(c)
        }
        return out
    }
}
