@testable import RaskladkaCore

/// US English and Russian – PC, by macOS key code: enough of both for the tests.
enum Fixture {
    static let codes: [(UInt16, Character, Character, Character, Character)] = [
        // code, EN plain, EN shift, RU plain, RU shift
        (0, "a", "A", "ф", "Ф"), (1, "s", "S", "ы", "Ы"), (2, "d", "D", "в", "В"),
        (3, "f", "F", "а", "А"), (4, "h", "H", "р", "Р"), (5, "g", "G", "п", "П"),
        (6, "z", "Z", "я", "Я"), (7, "x", "X", "ч", "Ч"), (8, "c", "C", "с", "С"),
        (9, "v", "V", "м", "М"), (11, "b", "B", "и", "И"), (12, "q", "Q", "й", "Й"),
        (13, "w", "W", "ц", "Ц"), (14, "e", "E", "у", "У"), (15, "r", "R", "к", "К"),
        (16, "y", "Y", "н", "Н"), (17, "t", "T", "е", "Е"), (31, "o", "O", "щ", "Щ"),
        (32, "u", "U", "г", "Г"), (34, "i", "I", "ш", "Ш"), (35, "p", "P", "з", "З"),
        (37, "l", "L", "д", "Д"), (38, "j", "J", "о", "О"), (40, "k", "K", "л", "Л"),
        (45, "n", "N", "т", "Т"), (46, "m", "M", "ь", "Ь"),
        (33, "[", "{", "х", "Х"), (30, "]", "}", "ъ", "Ъ"), (41, ";", ":", "ж", "Ж"),
        (39, "'", "\"", "э", "Э"), (43, ",", "<", "б", "Б"), (47, ".", ">", "ю", "Ю"),
        (44, "/", "?", ".", ","), (50, "`", "~", "ё", "Ё"),
        (18, "1", "!", "1", "!"), (19, "2", "@", "2", "\""),
        (20, "3", "#", "3", "№"), (21, "4", "$", "4", ";"), (22, "6", "^", "6", ":"), (26, "7", "&", "7", "?"),
        (25, "9", "(", "9", "("), (29, "0", ")", "0", ")"),
    ]

    static var keyMap: KeyMap {
        var en: [UInt16: KeyMap.Entry] = [:]
        var ru: [UInt16: KeyMap.Entry] = [:]
        for (code, ep, es, rp, rs) in codes {
            en[code] = .init(plain: ep, shifted: es)
            ru[code] = .init(plain: rp, shifted: rs)
        }
        return KeyMap([.en: en, .ru: ru])
    }

    /// The key presses that type `text` in `layout`.
    static func keys(_ text: String, in layout: Layout) -> [Key] {
        text.map { ch in
            for (code, ep, es, rp, rs) in codes {
                let (p, s) = layout == .en ? (ep, es) : (rp, rs)
                if ch == p { return .char(code: code, shift: false, caps: false) }
                if ch == s { return .char(code: code, shift: true, caps: false) }
            }
            fatalError("no key for \(ch) in \(layout)")
        }
    }
}

final class Words: WordChecker {
    var words: [Layout: Set<String>]
    init(en: Set<String> = [], ru: Set<String> = []) {
        words = [.en: en, .ru: ru]
    }
    /// Words the checker knows but won't offer as completions, like a rare word
    /// the system's completion list leaves out.
    var unlisted: [Layout: Set<String>] = [:]
    func isWord(_ word: String, in layout: Layout) -> Bool {
        words[layout]?.contains(word) == true || unlisted[layout]?.contains(word) == true
    }
    func startsWord(_ prefix: String, in layout: Layout) -> Bool? {
        words[layout]?.contains { $0.hasPrefix(prefix) } == true
    }
}

/// Drives an engine the way the event tap does, with a clock and an input
/// source that follows `.select` actions.
final class Driver {
    let engine: Engine
    var layout: Layout = .en
    var now = 100.0
    var auto = true
    /// What the text field would show.
    var screen = ""

    init(en: Set<String> = [], ru: Set<String> = []) {
        engine = Engine(keyMap: Fixture.keyMap, dict: Words(en: en, ru: ru))
        // Like the app's Accessibility check: look at the character before the word.
        engine.isGlued = { [unowned self] typed in
            guard let c = self.screen.dropLast(typed.count).last else { return false }
            return c.isLetter || c.isNumber || c == "@" || c == "#"
        }
    }

    @discardableResult
    func press(_ key: Key, char: Character? = nil) -> Verdict {
        now += 0.05
        let v = engine.keyDown(key, layout: layout, autoAllowed: auto, now: now)
        switch v {
        case .pass:
            apply(key)
        case let .passAs(c):
            screen.append(c)
        case let .replace(actions):
            run(actions, boundary: key)
        }
        return v
    }

    @discardableResult
    func type(_ text: String, in l: Layout? = nil) -> [Verdict] {
        let typing = l ?? layout
        return text.map { ch in
            if ch == " " { return press(.space) }
            return press(Fixture.keys(String(ch), in: typing)[0])
        }
    }

    @discardableResult
    func hotkey() -> [Action] {
        now += 0.05
        let a = engine.hotkey(layout: layout, autoAllowed: auto, now: now)
        run(a, boundary: nil)
        return a
    }

    /// Lets time pass so the forced-layout window closes.
    func wait() { now += 5 }

    /// The user switches the layout by hand (Ctrl+Space, the menu bar).
    func switchTo(_ l: Layout) {
        wait()
        _ = press(.reset)
        layout = l
        engine.inputSourceChanged(to: l, now: now)
    }

    func backspace(_ n: Int) {
        for _ in 0..<n { press(.backspace) }
    }

    private func apply(_ key: Key) {
        switch key {
        case let .char(code, shift, caps):
            let s = Stroke(code: code, shift: shift, caps: caps, layout: layout)
            screen.append(Fixture.keyMap.char(s)!)
        case .space: screen.append(" ")
        case .enter: screen.append("\n")
        case .backspace: if !screen.isEmpty { screen.removeLast() }
        case .deleteWord:
            // ⌥⌫: spaces before the caret, then the word.
            while screen.last == " " { screen.removeLast() }
            while let c = screen.last, c != " " { screen.removeLast() }
        case .reset, .held: break
        }
    }

    private func run(_ actions: [Action], boundary: Key?) {
        for a in actions {
            switch a {
            case let .deleteBack(n): screen.removeLast(n)
            case let .type(s): screen += s
            case .repostBoundary: if let b = boundary { apply(b) }
            case let .select(l): layout = l
            }
        }
    }
}
