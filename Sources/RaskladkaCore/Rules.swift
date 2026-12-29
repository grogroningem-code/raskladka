/// Text rules the engine uses to decide whether a word was typed in the wrong layout.
enum Rules {
    /// Words of one or two letters are judged only by these lists, never by the
    /// spell checker, which accepts almost any short letter pair as an abbreviation.
    /// Two-letter words that also read as a short word in the other layout and
    /// are typed on purpose, so they are left alone: "vs" is "мы". The spell
    /// checker can't decide this: it accepts "ye", "pf", "цу", "шт" and more.
    static let keepTwoLetter: [Layout: Set<String>] = [
        .en: ["vs"],
        .ru: [],
    ]

    static let short: [Layout: Set<String>] = [
        .ru: [
            "я", "и", "в", "а", "к", "с", "у", "о",
            "ты", "мы", "вы", "он", "не", "на", "но", "по", "за", "до", "из", "от",
            "же", "ли", "бы", "да", "то", "во", "ко", "со", "об", "её", "ее", "их",
            "им", "ей", "ну", "уж", "мне", "ой",
        ],
        .en: [
            "a", "i",
            "is", "it", "in", "on", "at", "to", "of", "be", "we", "he", "me", "my",
            "no", "so", "do", "go", "if", "or", "as", "an", "by", "up", "us", "am",
            "hi", "ok", "oh",
        ],
    ]

    /// Punctuation people type on purpose next to a word. When it sits around a
    /// converted word it is kept as typed: "ltkf?" -> "дела?", not "дела,".
    static let sentencePunctuation: Set<Character> = [
        ".", ",", "!", "?", ":", "(", ")", "\"", "«", "»", "…", "-",
    ]

    static func isLetter(_ c: Character, of layout: Layout) -> Bool {
        guard c.isLetter, let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1 else {
            return false
        }
        switch layout {
        case .ru: return (0x0400...0x04FF).contains(v)
        case .en: return (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v)
        }
    }

    /// Splits off the non-letters at both ends: "(ghbdtn?" -> lead 1, "ghbdtn", trail 1.
    static func trim(_ s: String) -> (lead: Int, core: String, trail: Int) {
        let chars = Array(s)
        var lo = 0
        var hi = chars.count
        while lo < hi, !chars[lo].isLetter { lo += 1 }
        while hi > lo, !chars[hi - 1].isLetter { hi -= 1 }
        return (lo, String(chars[lo..<hi]), chars.count - hi)
    }

    /// "@yef", "#general", "(@yef": a name or channel being typed on English. The
    /// same keys type a quote or "№" in Russian, so a word closed by "@" as well
    /// ("@ghbdtn@") is a quoted Russian word, not a mention.
    static func isMention(_ s: String, in layout: Layout) -> Bool {
        guard layout == .en else { return false }
        let t = trim(s)
        let lead = s.prefix(t.lead)
        if lead.contains("#") { return true }
        return lead.contains("@") && !s.suffix(t.trail).contains("@")
    }

    /// Only letters of the layout's alphabet, with a hyphen (and, in English, an
    /// apostrophe) allowed between letters: "кто-то", "don't".
    static func isCleanWord(_ s: String, in layout: Layout) -> Bool {
        let chars = Array(s)
        guard let first = chars.first, let last = chars.last,
              isLetter(first, of: layout), isLetter(last, of: layout) else { return false }
        for c in chars where !isLetter(c, of: layout) {
            if c == "-" { continue }
            if layout == .en, c == "'" || c == "’" { continue }
            return false
        }
        return true
    }

    /// "DJ", "CEO", "NASA": short and all capitals. Read as an abbreviation, never converted.
    static func isAbbreviation(_ s: String) -> Bool {
        let letters = s.filter(\.isLetter)
        return (2...4).contains(letters.count) && letters.allSatisfy(\.isUppercase)
    }

    /// "iPhone", "gHbdtn": capitals after the first letter without the whole word
    /// being upper case. Brand names and code identifiers; never touched.
    static func oddCase(_ s: String) -> Bool {
        let letters = s.filter(\.isLetter)
        let upper = letters.filter(\.isUppercase).count
        if upper == 0 || upper == letters.count { return false }
        return !(upper == 1 && letters.first!.isUppercase)
    }
}
