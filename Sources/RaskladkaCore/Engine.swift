/// Answers "is this a real word in this language?". The app backs it with the
/// macOS spell checker; tests use a word list.
public protocol WordChecker: AnyObject {
    func isWord(_ word: String, in layout: Layout) -> Bool
    /// Whether some word starts with `prefix`; nil when the checker can't tell.
    func startsWord(_ prefix: String, in layout: Layout) -> Bool?
}

public extension WordChecker {
    func startsWord(_ prefix: String, in layout: Layout) -> Bool? { nil }
}

/// What the event tap feeds the engine for one key press.
public enum Key: Equatable, Sendable {
    case char(code: UInt16, shift: Bool, caps: Bool)
    case space
    case enter
    case backspace
    /// ⌥⌫: deletes the word before the caret (and the spaces after it).
    case deleteWord
    /// A letter key held down: macOS repeats it or opens the accent picker, so
    /// what is on screen is no longer known until the next Space.
    case held
    /// Anything that moves the cursor or leaves the text field: arrows, Tab, Esc,
    /// shortcuts with Cmd / Ctrl / Option, a mouse click, another app, key repeat.
    case reset
}

/// Something the app must do, in order, instead of letting the key through.
public enum Action: Equatable, Sendable {
    case deleteBack(Int)
    case type(String)
    /// Post the swallowed Space or Return again, after the corrected word.
    case repostBoundary
    case select(Layout)
}

public enum Verdict: Equatable, Sendable {
    case pass
    /// Let the key through but make it type this character: used for a moment
    /// after a switch, so keys typed before macOS has applied it land in the new layout.
    case passAs(Character)
    /// Swallow the key and do these actions instead.
    case replace([Action])
}

/// The layout-switching logic, with no knowledge of event taps or AppKit.
///
/// It keeps the word being typed as key positions. At Space or Return it reads
/// the word in both layouts and converts it only when the typed text is not a
/// word, the other reading is a real word, and nothing else (digits, odd
/// capitals, a short abbreviation, an exception rule, text glued to the
/// word that we never saw) says to leave it.
public final class Engine {
    public var keyMap: KeyMap
    public var autoSwitch = true
    /// Backspace right after an automatic fix puts the old text back. Off by
    /// default: Backspace usually means "change the ending"; the hotkey undoes.
    public var backspaceUndo = false
    /// Switch in the middle of a word, once its first letters can't start a word
    /// in this layout but do in the other one.
    public var midWord = false
    /// Why a word of three or more letters was not switched in the middle: a
    /// reason name for the log, never the text.
    public var onMidWordSkip: ((String) -> Void)?
    /// Minimum letters before a word is switched in the middle.
    static let midWordLetters = 3
    /// Words never converted automatically. The app saves them.
    public private(set) var rules: [ExceptionRule]
    /// Called with the full rule list whenever it changes.
    public var onRulesChange: (([ExceptionRule]) -> Void)?
    /// Called when the user has put back the same conversion twice, so the app
    /// can offer to remember a rule. Nothing is remembered without the user.
    public var onSuggest: ((RuleSuggestion) -> Void)?
    /// Asked before converting a word whose start we did not see (after a click,
    /// an arrow key, a new app): does `typed`, the part of the word on screen so
    /// far, follow a letter, a digit, "@" or "#" directly? nil = can't tell
    /// (or the app has not caught up with the typing), which means convert.
    public var isGlued: ((_ typed: String) -> Bool?)?

    /// Longer tokens are URLs, hashes, tokens: never converted.
    public static let maxToken = 40
    /// How long after a switch keys are forced into the new layout.
    public static let forceWindow = 0.6
    /// How long after a conversion Backspace undoes it.
    public static let undoWindow = 1.5
    /// Reverts of the same word (Backspace undo or the hotkey), or manual fixes of
    /// a word it left alone, before a rule is offered.
    public static let revertsToAsk = 2
    /// How soon after erasing a word retyping it in the other layout counts as a fix.
    public static let retypeWindow = 20.0

    /// What an automatic conversion replaced, kept so it can be put back.
    struct Converted {
        var oldText: String         // what was on screen, with a carried short word
        var newText: String         // what we typed instead
        var oldStrokes: [Stroke]
        var source: Layout
        var learnKey: String        // the typed word's letters, lower case
        var typedCore: String
        var newCore: String
        /// A mid-word fix erased before its word was finished: `oldStrokes` is
        /// only how the word began.
        var partial = false
    }

    struct Word {
        var strokes: [Stroke]
        var trailing: Int           // spaces typed after it
        var converted: Converted?   // set when the engine converted it on its own
        /// The engine converted this word at some point (even if put back since):
        /// switching it by hand is not a fix of a word the engine left alone.
        var ours = false
        /// Short words typed just before it, oldest first, that may go along
        /// with it when a later word shows the layout was wrong: "b z nt,z".
        var before: [[Stroke]] = []
    }

    /// The short words before `cur` that would go along with it, by the word's own
    /// `carries` test. `nearest` is the one right before it.
    private func carriedWords(from L: Layout) -> (old: String, new: String, nearest: [Stroke])? {
        // `ours`: put back by hand, so it stays.
        guard let p = prev, p.trailing == 1, p.converted == nil, !p.ours else { return nil }
        var old = "", new = ""
        for w in (p.before + [p.strokes]).reversed() {
            guard w.allSatisfy({ $0.layout == L }), let typed = keyMap.text(w),
                  let alt = keyMap.text(w.map(\.flipped)), carries(typed: typed, alt: alt, from: L) else { break }
            old = typed + " " + old
            new = alt + " " + new
        }
        return old.isEmpty ? nil : (old, new, p.strokes)
    }

    /// The short words before the word being finished, for `Word.before`.
    private var shortWordsBefore: [[Stroke]] {
        guard let p = prev, p.trailing == 1, p.converted == nil, !p.ours, p.strokes.count <= 2 else { return [] }
        return (p.before + [p.strokes]).suffix(2)     // three with the nearest one
    }

    let dict: WordChecker
    private(set) var cur: [Stroke] = []
    /// The start of `cur` was not seen: it may continue text already on screen.
    private var unsure = true
    private var overflow = false
    /// `overflow` because a key was held: Backspace does not end it.
    private var heldKey = false
    /// ⌥⌫ just took a name and left its "@": the next word follows it directly.
    private var afterMark = false
    /// `cur` was reopened with Backspace: its characters are on screen for good.
    private var reopened = false
    private var prev: Word?
    private var undoUntil: Double?
    private var revertCounts: [String: Int] = [:]
    /// Words the engine left alone that the user then switched by hand.
    private var fixCounts: [String: Int] = [:]
    /// The last hotkey fix of the previous word, so pressing the hotkey again to
    /// undo it un-counts it.
    private var lastFix: (key: String, result: [Stroke])?
    /// A hotkey switch of the word being typed; counted at Space only if the
    /// word was not typed on or switched back.
    private var curFix: (from: [Stroke], to: [Stroke])?
    /// The word as it was before Backspace started eating it.
    private var deleting: [Stroke]?
    /// A word erased completely, to recognise it retyped in the other layout.
    /// `converted` is set when it was one of our conversions: retyping the
    /// original then means "put it back".
    private var erased: (strokes: [Stroke], at: Double, converted: Converted?)?
    /// The conversion `cur` came from, when reopened with Backspace.
    private var curFrom: Converted?
    /// The whole mid-word fix being erased, taken when Backspace starts on it.
    private var deletingFrom: Converted?
    /// A word the hotkey put back to how it was typed: not converted again at Space.
    private var keepCur: [Stroke]?
    /// The word being typed was switched in the middle: the keys typed before the
    /// switch, as typed, and a short word before it that went along.
    private struct Early {
        var orig: [Stroke]
        var source: Layout
        var carried: (old: String, new: String)?
        var carriedStrokes: [Stroke]?
    }
    private var early: Early?
    /// No mid-word switch for the rest of this word (put back with the hotkey,
    /// or the app said it continues a word).
    private var noEarly = false
    /// The hotkey put a mid-word switch back: counted at the end of the word.
    private var earlyReverted: Converted?
    /// For the first word after a click: the app's answer about the text before it.
    private var earlyGlued: Bool??

    static func sameKeys(_ a: [Stroke], _ b: [Stroke]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.code == $1.code && $0.layout == $1.layout }
    }
    /// The word a reset dropped (typically the layout shortcut), and how many
    /// Backspaces have eaten into it since: deleting all of it counts as erasing
    /// it, so "switch, delete, retype" is recognised like "delete, switch, retype".
    private var seen: (strokes: [Stroke], trailing: Int, deleted: Int, at: Double, converted: Converted?)?
    /// The engine's clock as of the last event, for `seen` set from reset().
    private var clock = 0.0
    /// `cur` is a word the engine converted, reopened with Backspace: switching
    /// or erasing it is not a fix of a word the engine left alone.
    private var curConverted = false
    private var pending: (layout: Layout, until: Double)?
    /// The last layout we selected, to recognise our own switch when macOS is slow to report it.
    private var lastSelected: Layout?

    public init(keyMap: KeyMap, dict: WordChecker, rules: [ExceptionRule] = []) {
        self.keyMap = keyMap
        self.dict = dict
        self.rules = []
        // Lists saved by older versions can hold several rules for one word.
        for r in rules { self.rules = Self.adding(r, to: self.rules, flip: flip(r.text)) }
    }

    // MARK: Rules

    public func addRule(_ rule: ExceptionRule) {
        guard !rule.text.isEmpty else { return }
        rules = Self.adding(rule, to: rules, flip: flip(rule.text))
        onRulesChange?(rules)
    }

    /// The rules `rule` takes the place of: any other one for the same letters,
    /// and for an always rule the one that switches its result back again.
    public func replaced(by rule: ExceptionRule) -> [ExceptionRule] {
        Self.replaced(by: rule, in: rules, flip: flip(rule.text))
    }

    private static func replaced(by rule: ExceptionRule, in rules: [ExceptionRule], flip: String?) -> [ExceptionRule] {
        rules.filter { r in
            r != rule && (r.text == rule.text || (r.convert && rule.convert && r.text == flip))
        }
    }

    private static func adding(_ rule: ExceptionRule, to rules: [ExceptionRule], flip: String?) -> [ExceptionRule] {
        let out = replaced(by: rule, in: rules, flip: flip)
        return rules.filter { $0 != rule && !out.contains($0) } + [rule]
    }

    /// `text` as the same keys read in the other layout ("ghbdtn" -> "привет");
    /// nil when it has no letters, or a character the layout can't type.
    public func flip(_ text: String) -> String? {
        guard let L = Layout.allCases.first(where: { l in text.contains { Rules.isLetter($0, of: l) } }),
              let keys = keyMap.strokes(text.lowercased(), in: L) else { return nil }
        return keyMap.text(keys.map(\.flipped))
    }

    /// What an always rule for `text` should store. Someone who enters the word
    /// they want ("о") instead of what comes out wrong ("j") gets the latter.
    public func alwaysText(_ text: String) -> String {
        guard let L = Layout.allCases.first(where: { l in text.contains { Rules.isLetter($0, of: l) } }),
              let other = flip(text) else { return text }
        let here = isWord(text, in: L, typed: false), there = isWord(other, in: L.other, typed: false)
        if here != there { return here ? other : text }
        // Unknown both ways, or only part of a word: the likelier letters are the wanted ones.
        guard text.count >= 3 else { return text }
        let clean = Rules.isCleanWord(text, in: L), otherClean = Rules.isCleanWord(other, in: L.other)
        if clean != otherClean { return clean ? other : text }
        let better = Bigrams.score(text, in: L, ended: false) > Bigrams.score(other, in: L.other, ended: false) + 0.5
        return better ? other : text
    }

    public func removeRule(_ rule: ExceptionRule) {
        rules.removeAll { $0 == rule }
        onRulesChange?(rules)
    }

    public func forget() {
        rules = []
        revertCounts = [:]
        fixCounts = [:]
        onRulesChange?(rules)
    }

    /// `word` is the letters; `token` everything typed, for rules that name punctuation.
    private func blocked(_ word: String, token: String) -> Bool {
        neverRank(word, token: token) != nil
    }

    /// Which rule wins when several match: an exact one, then the newest.
    private func rank(_ i: Int) -> Int { (rules[i].kind == .exact ? 1_000_000 : 0) + i }

    private func neverRank(_ word: String, token: String) -> Int? {
        rules.indices.filter { i in
            let r = rules[i]
            return !r.convert && (r.matches(word) || (r.text.contains { !$0.isLetter } && r.matches(token)))
        }.map(rank).max()
    }

    /// Counts a word switched by hand that the engine had left alone; the second
    /// time, offers to always switch it. Returns the count key.
    /// Not counted: automatic switching off here (an always rule would do nothing),
    /// a never rule covers the word (it would win), or the engine would have
    /// converted it at Space anyway.
    @discardableResult
    private func fixedByHand(_ strokes: [Stroke], allowed: Bool) -> String? {
        guard allowed, autoSwitch,
              let L = strokes.first?.layout, strokes.allSatisfy({ $0.layout == L }),
              let typed = keyMap.text(strokes), let alt = keyMap.text(strokes.map(\.flipped)),
              typed.count == strokes.count, alt.count == strokes.count,
              !typed.contains(where: \.isNumber) else { return nil }
        let t = Rules.trim(typed)
        let end = strokes.count - t.trail
        guard t.lead < end, let coreAlt = keyMap.text(strokes[t.lead..<end].map(\.flipped)) else { return nil }
        let k = Self.ruleSpan(typed, alt)
        // One letter is enough ("z" -> "я"), as long as it is a letter in both
        // layouts: "," -> "б" every time would eat every comma.
        // Not a mention either: the rule would only ever hit the plain word.
        guard !k.typed.isEmpty, !Rules.isMention(typed, in: L),
              k.typed.count >= 2 || (k.typed.allSatisfy(\.isLetter) && k.alt.allSatisfy(\.isLetter)),
              !blocked(t.core, token: typed),
              // A real word as typed is never something to switch every time.
              !isWord(t.core, in: L, typed: true),
              // Would the engine have converted it at Space anyway?
              judge(typed: typed, alt: alt, from: L) == nil,
              judge(typed: t.core, alt: coreAlt, from: L) == nil,
              forcedSpan(strokes) == nil else { return nil }
        let key = "\(L.rawValue):\(k.typed.lowercased())"
        fixCounts[key, default: 0] += 1
        if fixCounts[key, default: 0] >= Self.revertsToAsk {
            fixCounts[key] = nil
            onSuggest?(RuleSuggestion(typed: k.typed, converted: k.alt, layout: L, convert: true))
        }
        return key
    }

    /// The part of a token an always rule is about: everything but the ends
    /// that are not a letter in either layout. ";bpym" stays ";bpym" (";" is
    /// "ж"), "ghbdtn!" becomes "ghbdtn". Both strings have one character per key.
    static func ruleSpan(_ typed: String, _ alt: String) -> (typed: String, alt: String) {
        let a = Array(typed), b = Array(alt)
        guard a.count == b.count else { return ("", "") }
        func letter(_ i: Int) -> Bool { a[i].isLetter || b[i].isLetter }
        var lo = 0, hi = a.count
        while lo < hi, !letter(lo) { lo += 1 }
        while hi > lo, !letter(hi - 1) { hi -= 1 }
        return (String(a[lo..<hi]), String(b[lo..<hi]))
    }

    private func unfix(_ key: String) {
        if let n = fixCounts[key], n > 0 { fixCounts[key] = n - 1 }
    }

    /// Counts a put-back conversion; the second time, offers a rule.
    private func reverted(_ c: Converted) {
        revertCounts[c.learnKey, default: 0] += 1
        guard revertCounts[c.learnKey, default: 0] >= Self.revertsToAsk else { return }
        revertCounts[c.learnKey] = nil
        onSuggest?(RuleSuggestion(typed: c.typedCore, converted: c.newCore, layout: c.source))
    }

    // MARK: Events

    public func keyDown(_ key: Key, layout: Layout?, autoAllowed: Bool, now: Double) -> Verdict {
        expirePending(now)
        clock = now
        if let s = seen, now - s.at > Self.retypeWindow { seen = nil }
        guard let tis = layout else {
            reset()
            pending = nil
            return .pass
        }
        let eff = pending?.layout ?? tis

        switch key {
        case .reset:
            // Tab, Esc, an arrow, a shortcut: the end of a word switched in the
            // middle, checked as at Space; the key is sent on after any put-back.
            if let e = early, !cur.isEmpty {
                let v = endMidWord(e, enter: true, now: now)
                unsure = true
                return v
            }
            reset()
            return .pass

        case let .char(code, shift, caps):
            undoUntil = nil
            deleting = nil
            deletingFrom = nil
            seen = nil
            if cur.isEmpty {
                reopened = false
                lastFix = nil
                curConverted = false
                curFix = nil
                early = nil
                noEarly = false
                earlyReverted = nil
                earlyGlued = nil
            }
            let s = Stroke(code: code, shift: shift, caps: caps, layout: eff)
            guard let c = keyMap.char(s) else {
                reset()
                return .pass
            }
            // A layout change we were not told about: what came before is another
            // token, unless it is only punctuation ("@" just before a name).
            if let last = cur.last, last.layout != eff, pending == nil, !rereadPunctuation(in: eff) {
                reset()
            }
            if !overflow {
                cur.append(s)
                if cur.count > Self.maxToken {
                    // Far too long for a word: a mid-word switch goes back, with the key just typed.
                    var actions: [Action]?
                    if let e = early {
                        let orig = e.orig + cur[e.orig.count...].map(\.flipped)
                        if let back = keyMap.text(orig), let shown = keyMap.text(Array(cur.dropLast())) {
                            actions = [.deleteBack((e.carried?.new.count ?? 0) + shown.count),
                                       .type((e.carried?.old ?? "") + back), .select(e.source)]
                            select(e.source, now)
                        }
                    }
                    reset()
                    overflow = true
                    if let actions { return .replace(actions) }
                } else if let e = early, e.source == .en, keyMap.char(s.flipped) == "@",
                          let shown = keyMap.text(cur.dropLast()),
                          let typed = keyMap.text((e.orig + cur[e.orig.count...].map(\.flipped)).dropLast()),
                          !looksRight(Rules.trim(shown).core, over: Rules.trim(typed).core, in: .ru) {
                    // "yef@": an address, not a quoted Russian word.
                    return .replace(putBackEarly(e, onScreen: shown.count, now) ?? [])
                } else if midWord, autoSwitch, autoAllowed, let actions = switchMidWord(now) {
                    return .replace(actions)
                }
            }
            return pending != nil ? .passAs(c) : .pass

        case .held:
            let v = keyDown(.reset, layout: layout, autoAllowed: autoAllowed, now: now)
            heldKey = true
            overflow = true     // ignored to the next Space, like a token too long to be a word
            return v

        case .space:
            return boundary(enter: false, autoAllowed: autoAllowed, now: now)

        case .enter:
            return boundary(enter: true, autoAllowed: autoAllowed, now: now)

        case .backspace:
            if backspaceUndo, let until = undoUntil, now <= until, cur.isEmpty, let p = prev, p.trailing == 1,
               let c = p.converted {
                undoUntil = nil
                prev = Word(strokes: c.oldStrokes, trailing: 1, converted: nil, ours: true)
                select(c.source, now)
                reverted(c)
                return .replace([.deleteBack(c.newText.count + 1), .type(c.oldText + " "), .select(c.source)])
            }
            undoUntil = nil
            if overflow {
                if !heldKey { reset() }
                return .pass
            }
            if !cur.isEmpty {
                if deleting == nil { deleting = cur; deletingFrom = earlyWhole(cur) }
                cur.removeLast()
                if var e = early, e.orig.count > cur.count {
                    e.orig.removeLast(e.orig.count - cur.count)
                    early = cur.isEmpty ? nil : e
                }
                if cur.isEmpty { earlyReverted = nil }
                if cur.isEmpty, let d = deleting {
                    // Ours: only a still-standing conversion can be put back by retyping.
                    erased = !curConverted ? (d, now, nil) : (curFrom ?? deletingFrom).map { (d, now, $0) }
                    deleting = nil
                    deletingFrom = nil
                    curConverted = false
                    curFrom = nil
                }
            } else if var p = prev {
                p.trailing -= 1
                if p.trailing <= 0 {
                    // Back inside the last word; its start is still known.
                    cur = p.strokes
                    reopened = true
                    curConverted = p.converted != nil || p.ours
                    curFrom = p.converted
                    curFix = nil
                    // The short words before it are still there, a space away.
                    prev = p.before.last.map {
                        Word(strokes: $0, trailing: 1, converted: nil, before: p.before.dropLast())
                    }
                } else {
                    prev = p
                }
            } else {
                // Deleting text we never saw, or the word a layout switch just dropped.
                let s = seen
                reset()
                seen = nil
                if var s, now - s.at <= Self.retypeWindow {
                    s.deleted += 1
                    if s.deleted == s.strokes.count + s.trailing {
                        erased = (s.strokes, now, s.converted)
                    } else if s.deleted < s.strokes.count + s.trailing {
                        seen = s
                    }
                }
            }
            return .pass

        case .deleteWord:
            undoUntil = nil
            var target: (strokes: [Stroke], at: Double, converted: Converted?)?
            if !cur.isEmpty {
                // The whole word, even if Backspace already ate the end of it.
                let whole = deleting ?? cur
                let from = curFrom ?? deletingFrom ?? earlyWhole(whole)
                target = !curConverted ? (whole, now, nil) : from.map { (whole, now, $0) }
            } else if let p = prev {
                target = p.converted.map { (p.strokes, now, $0) } ?? (p.ours ? nil : (p.strokes, now, nil))
            } else if let s = seen {
                target = (s.strokes, now, s.converted)
            }
            let mention = target.flatMap { t in
                keyMap.text(t.strokes).map { Rules.isMention($0, in: t.strokes[0].layout) && !Rules.trim($0).core.isEmpty }
            } ?? false
            reset()
            seen = nil
            erased = target
            afterMark = mention
            return .pass
        }
    }

    /// The convert hotkey: the word being typed, else the last word, else just
    /// switch the layout.
    public func hotkey(layout: Layout?, autoAllowed: Bool = true, now: Double) -> [Action] {
        expirePending(now)
        clock = now
        undoUntil = nil
        deleting = nil
        deletingFrom = nil
        guard let tis = layout else { return [] }
        if overflow { reset() }

        if !cur.isEmpty, let e = early {
            // Putting back a switch made in the middle of this word; the rest of
            // the word stays as typed, and it counts toward "never switch" at its end.
            guard let shown = keyMap.text(cur), let actions = putBackEarly(e, onScreen: shown.count, now) else { return [] }
            earlyReverted = Converted(oldText: "", newText: shown, oldStrokes: cur, source: e.source,
                                      learnKey: "", typedCore: "", newCore: "")
            return actions
        }

        if !cur.isEmpty {
            // Switched again after putting a mid-word switch back: no put-back to count.
            earlyReverted = nil
            let flipped = cur.map(\.flipped)
            guard let old = keyMap.text(cur), let new = keyMap.text(flipped) else { return [] }
            if let f = curFix, f.to == cur {
                curFix = nil            // switched back
            } else if let c = curFrom, Self.sameKeys(flipped, c.oldStrokes) {
                // Backspace reopened one of our conversions and the hotkey puts it back.
                reverted(c)
                curFrom = nil
                keepCur = flipped
            } else if let f = lastFix, f.result == cur {
                // Reopened with Backspace and switched back: un-count it.
                unfix(f.key)
                lastFix = nil
                curFix = nil
            } else if !curConverted {
                curFix = (cur, flipped)
            }
            cur = flipped
            let target = flipped[flipped.count - 1].layout
            select(target, now)
            return [.deleteBack(old.count), .type(new), .select(target)]
        }

        if let p = prev {
            let spaces = String(repeating: " ", count: p.trailing)
            if let c = p.converted {
                // Putting back one of our own conversions.
                prev = Word(strokes: c.oldStrokes, trailing: p.trailing, converted: nil, ours: true)
                select(c.source, now)
                reverted(c)
                return [.deleteBack(c.newText.count + p.trailing), .type(c.oldText + spaces), .select(c.source)]
            }
            let flipped = p.strokes.map(\.flipped)
            guard let old = keyMap.text(p.strokes), let new = keyMap.text(flipped) else { return [] }
            if !p.ours { noteHotkeyFix(p.strokes, flipped, allowed: autoAllowed) }
            prev = Word(strokes: flipped, trailing: p.trailing, converted: nil, ours: p.ours)
            let target = flipped[flipped.count - 1].layout
            select(target, now)
            return [.deleteBack(old.count + p.trailing), .type(new + spaces), .select(target)]
        }

        let target = (pending?.layout ?? tis).other
        select(target, now)
        return [.select(target)]
    }

    /// Undoes a switch made in the middle of the word being typed; the rest of it
    /// stays as typed. `onScreen`: how many of its characters are there already.
    private func putBackEarly(_ e: Early, onScreen: Int, _ now: Double) -> [Action]? {
        let orig = e.orig + cur[e.orig.count...].map(\.flipped)
        guard let back = keyMap.text(orig) else { return nil }
        early = nil
        noEarly = true
        cur = orig
        // The short word that went along goes back too.
        if let ps = e.carriedStrokes {
            prev = Word(strokes: ps, trailing: 1, converted: nil, ours: true)
        }
        select(e.source, now)
        return [.deleteBack((e.carried?.new.count ?? 0) + onScreen),
                .type((e.carried?.old ?? "") + back), .select(e.source)]
    }

    /// `cur` is only punctuation: keep it as the start of the word that follows,
    /// read in `layout`. macOS can report a layout switch a key too late.
    private func rereadPunctuation(in layout: Layout) -> Bool {
        guard !cur.isEmpty, !reopened, cur.allSatisfy({
            keyMap.char($0)?.isLetter == false && keyMap.char($0.flipped)?.isLetter == false
        }) else { return false }
        cur = cur.map { var s = $0; s.layout = layout; return s }
        return true
    }

    /// The hotkey switched a word the engine had left alone: count it, unless it
    /// only undoes the previous hotkey press.
    private func noteHotkeyFix(_ from: [Stroke], _ to: [Stroke], allowed: Bool) {
        if let f = lastFix, f.result == from {
            unfix(f.key)
            lastFix = nil
        } else if let key = fixedByHand(from, allowed: allowed) {
            lastFix = (key, to)
        } else {
            lastFix = nil
        }
    }

    /// macOS reports a new input source. Our own switch is expected, even late;
    /// any other means the user switched by hand, so what we remember no longer matches.
    public func inputSourceChanged(to layout: Layout?, now: Double) {
        expirePending(now)
        if let l = layout, l == pending?.layout || l == lastSelected {
            lastSelected = nil
            return
        }
        lastSelected = nil
        pending = nil
        // The word being typed is in the new layout already: the news is just late.
        if let l = layout, !cur.isEmpty, cur.allSatisfy({ $0.layout == l }) || rereadPunctuation(in: l) { return }
        reset()
    }

    /// Another app: also forget a word just erased, so retyping it there is not
    /// taken for a fix. Clicks and layout switches only call reset().
    public func leave() {
        reset()
        erased = nil
        seen = nil
    }

    public func reset() {
        // Keep the word being dropped, unless it is ours: see `seen`. If Backspace
        // already ate the end of it, keep the whole word and count those as deleted.
        if !cur.isEmpty {
            let whole = deleting ?? cur
            let from = curFrom ?? deletingFrom ?? earlyWhole(whole)
            seen = curConverted && from == nil ? nil
                : (whole, 0, whole.count - cur.count, clock, curConverted ? from : nil)
        } else if let p = prev {
            seen = p.converted != nil ? (p.strokes, p.trailing, 0, clock, p.converted)
                : p.ours ? nil : (p.strokes, p.trailing, 0, clock, nil)
        }
        cur = []
        prev = nil
        undoUntil = nil
        overflow = false
        heldKey = false
        afterMark = false
        unsure = true
        deleting = nil
        deletingFrom = nil
        lastFix = nil
        curConverted = false
        curFrom = nil
        curFix = nil
        keepCur = nil
        early = nil
        noEarly = false
        earlyReverted = nil
        earlyGlued = nil
    }

    // MARK: Decision

    private func boundary(enter: Bool, autoAllowed: Bool, now: Double) -> Verdict {
        undoUntil = nil
        defer { afterMark = false }
        if overflow {
            reset()
            seen = nil
            unsure = false   // the next word starts after this boundary
            return .pass
        }
        if cur.isEmpty {
            if enter { reset() } else { prev?.trailing += 1 }
            seen = nil
            unsure = false
            return .pass
        }
        let wasErased = erased
        erased = nil
        seen = nil
        deleting = nil
        deletingFrom = nil
        let fix = curFix
        curFix = nil
        if let e = early {
            return endMidWord(e, enter: enter, now: now)
        }
        // Switched in the middle and put back with the hotkey: count it now,
        // with the whole word, and leave the word as typed.
        var putBack = false
        if let r = earlyReverted {
            earlyReverted = nil
            putBack = true
            if let typed = keyMap.text(cur), let alt = keyMap.text(cur.map(\.flipped)) {
                let tc = Rules.trim(typed).core, ac = Rules.trim(alt).core
                if !tc.isEmpty, !ac.isEmpty {
                    reverted(Converted(oldText: typed, newText: alt, oldStrokes: cur, source: r.source,
                                       learnKey: tc.lowercased(), typedCore: tc, newCore: ac))
                }
            }
            curConverted = true    // the engine's own word: not a hand fix
        }
        // The word erased just before, retyped key for key in the other layout.
        var retyped = false
        if let e = wasErased, now - e.at <= Self.retypeWindow {
            if let c = e.converted {
                // Ours: the original keys, in the original layout.
                retyped = c.partial
                    ? cur.count >= c.oldStrokes.count && Self.sameKeys(Array(cur[..<c.oldStrokes.count]), c.oldStrokes)
                    : Self.sameKeys(cur, c.oldStrokes)
            } else if cur.count == e.strokes.count, let L = e.strokes.first?.layout,
                      cur.allSatisfy({ $0.layout == L.other }),
                      zip(cur, e.strokes).allSatisfy({ $0.code == $1.code }) {
                retyped = true
            }
        }
        // One of our conversions deleted and the original typed back: leave it as
        // typed this time, and count it as putting the conversion back.
        var keepAsTyped = false
        if retyped, var c = wasErased?.converted {
            keepAsTyped = true
            // Counted as the whole word typed back, which a rule can then name.
            if c.partial, let typed = keyMap.text(cur), let alt = keyMap.text(cur.map(\.flipped)) {
                let tc = Rules.trim(typed).core, ac = Rules.trim(alt).core
                c = Converted(oldText: typed, newText: alt, oldStrokes: cur, source: c.source,
                              learnKey: tc.lowercased(), typedCore: tc, newCore: ac)
            }
            reverted(c)
        }
        // Put back with the hotkey after Backspace reopened it: leave it too.
        if let k = keepCur, Self.sameKeys(cur, k) { keepAsTyped = true }
        keepCur = nil
        if putBack { keepAsTyped = true }
        if autoSwitch, autoAllowed, !keepAsTyped, let plan = autoPlan() {
            let target = plan.converted.source.other
            select(target, now)
            if enter {
                reset()
                seen = nil
            } else {
                prev = Word(strokes: plan.newStrokes, trailing: 1, converted: plan.converted, ours: true)
                cur = []
                undoUntil = now + Self.undoWindow
            }
            unsure = false
            return .replace([.deleteBack(plan.converted.oldText.count), .type(plan.converted.newText),
                             .repostBoundary, .select(target)])
        }
        var fixKey: String?
        if retyped, let e = wasErased, e.converted == nil {
            fixKey = fixedByHand(e.strokes, allowed: autoAllowed)
        }
        // A hotkey switch of the whole word, kept to the end of it.
        if fixKey == nil, let f = fix, f.to == cur {
            fixKey = fixedByHand(f.from, allowed: autoAllowed)
        }
        let ours = curConverted || keepAsTyped
        if enter {
            reset()
            seen = nil
        } else {
            prev = Word(strokes: cur, trailing: 1, converted: nil, ours: ours, before: shortWordsBefore)
            cur = []
            curConverted = false
            lastFix = fixKey.map { ($0, prev?.strokes ?? []) }
        }
        unsure = false
        return .pass
    }

    struct Plan {
        var converted: Converted
        var newStrokes: [Stroke]
    }

    /// The keys an always rule asks to switch, as a range of `strokes`; the keys
    /// outside it are kept as typed. An exact rule names its keys, so ";bpym"
    /// covers a leading ";" (ж) and ";bpym," keeps the comma. Other rules cover
    /// the letters, plus leading punctuation keys if the rule starts with them;
    /// trailing ones stay as typed ("ghbdtn;" with "starts with ghb" -> "привет;").
    func forcedSpan(_ strokes: [Stroke]) -> Range<Int>? {
        guard let L = strokes.first?.layout, strokes.allSatisfy({ $0.layout == L }),
              let typed = keyMap.text(strokes), typed.count == strokes.count,
              rules.contains(where: \.convert) else { return nil }
        let t = Rules.trim(typed)
        let end = strokes.count - t.trail
        guard t.lead < end else { return nil }
        let never = neverRank(t.core, token: typed) ?? -1
        let chars = Array(typed)
        let lower = String(chars).lowercased()
        let n = chars.count
        // Ends left out of a span must be punctuation as typed.
        func endsOK(_ i: Int, _ j: Int) -> Bool {
            !chars[..<i].contains(where: \.isLetter) && !chars[j...].contains(where: \.isLetter)
        }
        for i in rules.indices.filter({ rules[$0].convert && rank($0) > never }).sorted(by: { rank($0) > rank($1) }) {
            let r = rules[i]
            if r.kind == .exact {
                let k = r.text.count
                guard k <= n else { continue }
                let lc = Array(lower)
                for i in 0...(n - k) where String(lc[i..<(i + k)]) == r.text && endsOK(i, i + k) {
                    return i..<(i + k)
                }
            } else {
                // Leading punctuation keys only when the rule itself starts with one.
                let starts = r.text.first.map { !$0.isLetter } == true ? [t.lead, 0] : [t.lead]
                for i in starts where endsOK(i, end) && r.matches(String(chars[i..<end])) {
                    return i..<end
                }
            }
        }
        return nil
    }

    // MARK: Mid-word

    /// After each letter: when the word so far can't start a word in its layout
    /// but can in the other, retype it in the other layout and switch now.
    private func switchMidWord(_ now: Double) -> [Action]? {
        let skip: (String) -> [Action]? = { [weak self] why in
            if let self, self.cur.count >= Self.midWordLetters { self.onMidWordSkip?(why) }
            return nil
        }
        guard early == nil, !noEarly, earlyReverted == nil else { return nil }
        guard !curConverted else { return skip("converted") }
        guard curFix == nil else { return skip("hand-fix") }
        guard let L = cur.first?.layout, cur.allSatisfy({ $0.layout == L }) else { return skip("mixed-layouts") }
        guard let typed = keyMap.text(cur), typed.count == cur.count,
              !typed.contains(where: \.isNumber),
              // The key just typed must be a letter here: a comma after "he" ends
              // the word rather than being "б".
              typed.last?.isLetter == true,
              let alt = keyMap.text(cur.map(\.flipped)), alt.count == cur.count else { return skip("not-letters") }
        let chars = Array(typed), altChars = Array(alt)
        // Leading keys that are not letters here ("(", a quote) stay as typed,
        // or follow their key when that is not a letter in the other layout either.
        var lead = 0
        while lead < chars.count, !chars[lead].isLetter { lead += 1 }
        let core = String(chars[lead...])
        guard core.count >= Self.midWordLetters else { return nil }
        guard !Rules.oddCase(core), !Rules.isAbbreviation(core) else { return skip("case") }
        guard !Rules.isMention(typed, in: L) else { return skip("mention") }
        guard !earlyBlocked(core, token: typed) else { return skip("never-rule") }
        switch dict.startsWord(core.lowercased(), in: L) {
        case false?: break
        case true?: return nil      // ordinary: the letters start a word here
        case nil: return skip("lookup-failed-\(L.rawValue)")
        }
        // Where the word starts in the other layout: leading keys that are letters
        // there belong to it when the word still starts with them ("[jhj" is
        // "хоро"); otherwise they stay as typed ("\"ghb" is "\"при").
        func starts(_ i: Int) -> Bool {
            let a = String(altChars[i...])
            return a.allSatisfy(\.isLetter) && Rules.isCleanWord(a, in: L.other)
                && dict.startsWord(a.lowercased(), in: L.other) == true
        }
        var first = lead
        while first > 0, altChars[first - 1].isLetter { first -= 1 }
        var start = lead
        if first < lead, starts(first) {
            start = first
        } else if !starts(lead) {
            return skip("no-word-there")
        }
        // Letters that are a word as typed may end right here ("git", "pdf"), and
        // letters that look more like their own language than the other reading
        // ("git" against "пше") wait; the end of the word decides.
        if isWord(core, in: L, typed: true) { return skip("word-so-far") }
        if Bigrams.score(String(altChars[start...]), in: L.other, ended: false)
            <= Bigrams.score(core, in: L, ended: false) { return skip("looks-right") }
        // Retyping the original of a fix just deleted: the end of the word decides.
        if let e = erased, clock - e.at <= Self.retypeWindow, let c = e.converted {
            let n = min(cur.count, c.oldStrokes.count)
            if (c.oldStrokes.count >= cur.count || c.partial),
               Self.sameKeys(Array(c.oldStrokes[..<n]), Array(cur[..<n])) {
                return skip("retyped")
            }
        }
        // A word we did not see start may be the end of another one.
        if unsure {
            if earlyGlued == nil { earlyGlued = .some(afterMark ? true : isGlued?(String(chars.dropLast()))) }
            if earlyGlued! == true { noEarly = true; return skip("glued") }
        }
        var newStrokes: [Stroke] = []
        var newText = ""
        for i in cur.indices {
            let f = cur[i].flipped
            if i < start, let c = keyMap.char(f), c.isLetter {
                newStrokes.append(cur[i]); newText.append(chars[i])
            } else {
                newStrokes.append(f); newText.append(altChars[i])
            }
        }
        // A one- or two-letter word just before goes along: "z ghb" -> "я при".
        var carried: (old: String, new: String)?
        var carriedStrokes: [Stroke]?
        if let c = carriedWords(from: L) {
            carried = (c.old, c.new)
            carriedStrokes = c.nearest
            prev = nil
        }
        let onScreen = cur.count - 1 + (carried?.old.count ?? 0)
        early = Early(orig: cur, source: L, carried: carried, carriedStrokes: carriedStrokes)
        cur = newStrokes
        curConverted = true
        let target = L.other
        select(target, now)
        unsure = false
        return [.deleteBack(onScreen), .type((carried?.new ?? "") + newText), .select(target)]
    }

    /// The mid-word fix `strokes` (the word on screen) came from, whole.
    private func earlyWhole(_ strokes: [Stroke]) -> Converted? {
        guard let e = early, strokes.count >= e.orig.count else { return nil }
        let orig = e.orig + strokes[e.orig.count...].map(\.flipped)
        guard let back = keyMap.text(orig), let shown = keyMap.text(strokes) else { return nil }
        let tc = Rules.trim(back).core, nc = Rules.trim(shown).core
        return Converted(oldText: back, newText: shown, oldStrokes: orig, source: e.source,
                         learnKey: tc.lowercased(), typedCore: tc, newCore: nc, partial: true)
    }

    /// A never rule that this word could still turn out to match.
    private func earlyBlocked(_ core: String, token: String) -> Bool {
        if blocked(core, token: token) { return true }
        let p = core.lowercased()
        return rules.contains { r in
            guard !r.convert else { return false }
            switch r.kind {
            case .exact: return r.text.hasPrefix(p)
            case .prefix: return r.text.hasPrefix(p) || p.hasPrefix(r.text)
            case .contains: return p.contains(r.text)
            case .suffix: return false     // checked when the word ends
            }
        }
    }

    /// `new` is a word in `l`, or a longer one no dictionary has whose letters look
    /// clearly more like that language than `old`, the same keys as typed, does.
    private func looksRight(_ new: String, over old: String, in l: Layout) -> Bool {
        isWord(new, in: l, typed: false) || (new.count >= 5 && Rules.isCleanWord(new, in: l)
            && Bigrams.score(new, in: l, ended: true) > Bigrams.score(old, in: l.other, ended: true) + 0.5)
    }

    /// Space or Return after a word switched in the middle: keep it, or put it
    /// back when the finished word says the switch was wrong.
    private func endMidWord(_ e: Early, enter: Bool, now: Double) -> Verdict {
        early = nil
        let orig = e.orig + cur[e.orig.count...].map(\.flipped)
        let L = e.source
        guard let shown = keyMap.text(cur), let back = keyMap.text(orig) else {
            reset(); seen = nil; unsure = false
            return .pass
        }
        var shownText = shown
        var nc = Rules.trim(shown).core
        let tc = Rules.trim(back).core
        let carriedOld = e.carried?.old ?? "", carriedNew = e.carried?.new ?? ""
        var fixedEnd = false
        // "ghbdtn," after the switch reads "приветб": when that is no word but the
        // word without the end is, the end was punctuation, read in the old layout.
        if !isWord(nc, in: L.other, typed: false) {
            var i = cur.count
            var replaced = cur
            var text = Array(shown)
            var changed = false
            while i > e.orig.count {
                let k = cur[i - 1], ch = text[i - 1]
                if !ch.isLetter { i -= 1; continue }
                guard let back = keyMap.char(k.flipped), !back.isLetter else { break }
                replaced[i - 1] = k.flipped
                text[i - 1] = back
                changed = true
                i -= 1
            }
            let fixed = String(text)
            let fc = Rules.trim(fixed).core
            if changed, !fc.isEmpty, isWord(fc, in: L.other, typed: false) {
                cur = replaced
                shownText = fixed
                nc = fc
                fixedEnd = true
            }
        }
        // Digits in the word: never converted, as at Space.
        // Not a word in the new layout either (a name, "kubectl", a typo): back
        // as typed, unless an always rule asks for it.
        // A word as typed ("byre", whose prefix the checker didn't complete) goes
        // back. A word in neither dictionary (a name, "kubectl", "Raskladka") keeps
        // the new reading only when it is a clean word of five letters or more whose
        // letter pairs look clearly more like its language; short tokens ("jwt",
        // "csv"), names and typos go back as typed.
        // A mention ("@oleg" started on Russian) is a name, in no dictionary: it stays.
        let unknown = !Rules.isMention(shownText, in: L.other) && !looksRight(nc, over: tc, in: L.other)
        let wrong = !tc.isEmpty && (shown.contains(where: \.isNumber)
            || ((blocked(tc, token: back) || unknown || isWord(tc, in: L, typed: true)) && forcedSpan(orig) == nil))
        defer { unsure = false }
        if wrong {
            select(L, now)
            if enter {
                reset(); seen = nil
            } else {
                prev = Word(strokes: orig, trailing: 1, converted: nil, ours: true)
                cur = []
                curConverted = false
            }
            return .replace([.deleteBack(carriedNew.count + shown.count), .type(carriedOld + back),
                             .repostBoundary, .select(L)])
        }
        let c = Converted(oldText: carriedOld + back, newText: carriedNew + shownText, oldStrokes: orig, source: L,
                          learnKey: tc.lowercased(), typedCore: tc, newCore: nc)
        if enter {
            reset(); seen = nil
        } else {
            prev = Word(strokes: cur, trailing: 1, converted: c, ours: true)
            cur = []
            curConverted = false
            undoUntil = now + Self.undoWindow
        }
        return fixedEnd ? .replace([.deleteBack(shown.count), .type(shownText), .repostBoundary]) : .pass
    }

    private func autoPlan() -> Plan? {
        let L = cur[0].layout
        guard cur.allSatisfy({ $0.layout == L }),
              let typed = keyMap.text(cur),
              !typed.contains(where: \.isNumber) else { return nil }

        let chars = Array(typed)
        guard chars.count == cur.count, !Rules.isMention(typed, in: L) else { return nil }

        struct Candidate {
            var old: String
            var new: String
            var strokes: [Stroke]
            var judged: Judged
            var wholeToken: Bool
        }

        // The whole token, punctuation keys included: "k.,k." -> "люблю".
        func whole() -> Candidate? {
            let flipped = cur.map(\.flipped)
            guard let alt = keyMap.text(flipped), let k = judge(typed: typed, alt: alt, from: L) else { return nil }
            return Candidate(old: typed, new: alt, strokes: flipped, judged: k, wholeToken: true)
        }

        // Only the letters, keeping the punctuation as typed: "ltkf?" -> "дела?".
        let t = Rules.trim(typed)
        let end = cur.count - t.trail
        // Punctuation is read by key too, since the layouts put it in different
        // places ("?" in Russian – PC is Shift+7, which types "&" in English). A key
        // whose other reading is a letter ("," = "б") stays as typed.
        func ends(_ r: Range<Int>) -> (text: String, strokes: [Stroke]) {
            var text = "", strokes: [Stroke] = []
            for i in r {
                let f = cur[i].flipped
                if let c = keyMap.char(f), !c.isLetter {
                    text.append(c)
                    strokes.append(f)
                } else {
                    text.append(chars[i])
                    strokes.append(cur[i])
                }
            }
            return (text, strokes)
        }

        // The letters, with the punctuation around them read as above: "ltkf," -> "дела,".
        func lettersOnly() -> Candidate? {
            guard t.lead + t.trail > 0, !t.core.isEmpty else { return nil }
            let flippedCore = cur[t.lead..<end].map(\.flipped)
            guard let altCore = keyMap.text(flippedCore),
                  let k = judge(typed: t.core, alt: altCore, from: L) else { return nil }
            let lead = ends(0..<t.lead), trail = ends(end..<cur.count)
            return Candidate(old: typed, new: lead.text + altCore + trail.text,
                             strokes: lead.strokes + flippedCore + trail.strokes,
                             judged: k, wholeToken: true)
        }
        // An always rule: switch the keys it names, no dictionary.
        func forcedRule() -> Candidate? {
            guard let span = forcedSpan(cur) else { return nil }
            let flipped = cur[span].map(\.flipped)
            guard let alt = keyMap.text(flipped) else { return nil }
            // Learned and matched by its letters, like every other conversion.
            let k = Judged(typedCore: Rules.trim(String(chars[span])).core, newCore: Rules.trim(alt).core)
            let lead = ends(0..<span.lowerBound), trail = ends(span.upperBound..<cur.count)
            return Candidate(old: typed, new: lead.text + alt + trail.text,
                             strokes: lead.strokes + flipped + trail.strokes,
                             judged: k, wholeToken: true)
        }

        // Sentence punctuation at both ends: read the letters first, so "xnj," is
        // "что," and not the other real word "чтоб". The ends are still read by key.
        let around = Array(chars[..<t.lead]) + Array(chars[end...])
        let sentence = !around.isEmpty && around.allSatisfy { Rules.sentencePunctuation.contains($0) }
        let forced = forcedRule()
        if forced == nil, blocked(t.core, token: typed) { return nil }
        guard let pick = forced ?? (sentence ? (lettersOnly() ?? whole()) : (whole() ?? lettersOnly()))
        else { return nil }
        let oldPart = pick.old
        let newPart = pick.new
        let newStrokes = pick.strokes
        let j = pick.judged
        let wholeToken = pick.wholeToken

        // Only now (it may ask another app) check what is in front of a word we
        // did not see start.
        // When the app can't say (many browsers), convert: a new word is far more
        // likely than one typed onto the end of text we never saw.
        if unsure, afterMark || isGlued?(typed) == true { return nil }

        // A one- or two-letter word just before, in the same wrong layout and not
        // a word there, goes along: "z nt,z" -> "я тебя".
        var old = oldPart
        var new = newPart
        if wholeToken, let c = carriedWords(from: L) {
            old = c.old + old
            new = c.new + new
        }

        let c = Converted(oldText: old, newText: new, oldStrokes: cur, source: L,
                          learnKey: j.typedCore.lowercased(), typedCore: j.typedCore, newCore: j.newCore)
        return Plan(converted: c, newStrokes: newStrokes)
    }

    struct Judged {
        var typedCore: String
        var newCore: String
    }

    /// Returns the letters of both readings when `typed` (in L) should become `alt`.
    private func judge(typed: String, alt: String, from L: Layout) -> Judged? {
        let tc = Rules.trim(typed).core
        let ac = Rules.trim(alt).core
        guard !tc.isEmpty, !ac.isEmpty, !blocked(tc, token: typed) else { return nil }
        guard ac.count >= 2, !Rules.oddCase(tc), !Rules.isAbbreviation(tc) else { return nil }
        guard
              Rules.isCleanWord(ac, in: L.other),
              !isWord(tc, in: L, typed: true),
              isWord(ac, in: L.other, typed: false) else { return nil }
        return Judged(typedCore: tc, newCore: ac)
    }

    private func carries(typed: String, alt: String, from L: Layout) -> Bool {
        guard alt.count <= 2, typed.count == alt.count,
              !typed.contains(where: \.isNumber),
              typed.count == 1 || !Rules.isAbbreviation(typed),
              !blocked(typed, token: typed),
              Rules.isCleanWord(alt, in: L.other) else { return false }
        return !isWord(typed, in: L, typed: true) && isWord(alt, in: L.other, typed: false)
    }

    /// Short words go by the built-in lists, never the spell checker, which
    /// accepts most two-letter strings ("ye", "цу"). For the text as typed, a few
    /// two-letter words typed on purpose ("vs") count too, so they are left alone.
    private func isWord(_ w: String, in l: Layout, typed: Bool) -> Bool {
        let lw = w.lowercased()
        if lw.count <= 2 {
            if Rules.short[l]?.contains(lw) == true { return true }
            return typed && Rules.keepTwoLetter[l]?.contains(lw) == true
        }
        return dict.isWord(w, in: l) || (w != lw && dict.isWord(lw, in: l))
    }

    private func select(_ l: Layout, _ now: Double) {
        pending = (l, now + Self.forceWindow)
        lastSelected = l
    }

    private func expirePending(_ now: Double) {
        if let p = pending, now > p.until { pending = nil }
    }
}
