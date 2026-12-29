import AppKit
import RaskladkaCore

/// `Raskladka --selftest`: checks this Mac's real layouts and spell checker
/// against sample words, without an event tap. Prints and exits.
enum SelfTest {
    static func run() -> Int32 {
        let sources = InputSources()
        let words = SpellWords()
        print("layouts missing: \(sources.missing.map(\.rawValue)), dictionaries missing: \(words.missing.map(\.rawValue))")
        guard sources.missing.isEmpty, words.missing.isEmpty else { return 1 }

        // Find the key presses for a text in a layout from the real key map.
        let map = sources.keyMap
        func keys(_ text: String, _ l: Layout) -> [Key]? {
            var out: [Key] = []
            for ch in text {
                if ch == " " { out.append(.space); continue }
                var found: Key?
                for code in UInt16(0)..<128 {
                    for shift in [false, true] where found == nil {
                        if map.char(Stroke(code: code, shift: shift, caps: false, layout: l)) == ch {
                            found = .char(code: code, shift: shift, caps: false)
                        }
                    }
                }
                guard let k = found else { return nil }
                out.append(k)
            }
            return out
        }

        let cases: [(String, Layout, String)] = [
            ("ghbdtn ", .en, "привет "), ("руддщ ", .ru, "hello "), ("hello ", .en, "hello "),
            ("привет ", .ru, "привет "), ("z nt,z k.,k. ", .en, "я тебя люблю "),
            ("[jhjij ", .en, "хорошо "), ("ns ", .en, "ты "), ("vs ", .en, "vs "),
            ("git ", .en, "git "), ("ok ", .en, "ok "), ("herb ", .en, "herb "),
            ("Vjcrdf ", .en, "Москва "), ("ghjuhfvvf ", .en, "программа "),
            ("вщтэе ", .ru, "don't "), ("рщцфкуньщг ", .ru, "howareymou "),
            ("Raskladka ", .en, "Raskladka "), ("raskladka ", .en, "raskladka "),
            ("Кфылдфвлф ", .ru, "Raskladka "), ("kubectl ", .en, "kubectl "), ("ghbdnt ", .en, "привте "),
            ("pdf ", .en, "pdf "), ("jira ", .en, "jira "), ("github ", .en, "github "), ("jwt ", .en, "jwt "),
            ("@yef ", .en, "@yef "), ("@ye ", .en, "@ye "), ("#yef ", .en, "#yef "), ("@ghbdtn@ ", .en, "\"привет\" "),
            ("\"щдуп ", .ru, "@oleg "), ("yef@vfbk.com ", .en, "yef@vfbk.com "), ("b z nt,z ", .en, "и я тебя "),
            ("csv ", .en, "csv "), ("Zhenya ", .en, "Zhenya "),
            ("asdf ", .en, "asdf "), ("DJ CEO ", .en, "DJ CEO "), ("lf ", .en, "да "), ("yt ", .en, "не "),
        ]
        var failed = 0
        for (text, l, want) in cases {
            guard let ks = keys(text, l) else { print("?  no keys for \(text)"); failed += 1; continue }
            let engine = Engine(keyMap: map, dict: words)
            engine.isGlued = { _ in false }
            engine.midWord = true
            var mid = ""
            var screen = ""
            var layout = l
            var now = 1.0
            for k in ks {
                now += 0.05
                switch engine.keyDown(k, layout: layout, autoAllowed: true, now: now) {
                case .pass, .passAs:
                    if case let .char(code, shift, caps) = k {
                        screen.append(map.char(Stroke(code: code, shift: shift, caps: caps, layout: layout))!)
                    } else { screen.append(" ") }
                case let .replace(actions):
                    if case .char = k { mid = " (mid-word at \(screen.count + 1))" }
                    for a in actions {
                        switch a {
                        case let .deleteBack(n): screen.removeLast(n)
                        case let .type(s): screen += s
                        case .repostBoundary: screen.append(" ")
                        case let .select(t): layout = t
                        }
                    }
                }
            }
            let ok = screen == want
            if !ok { failed += 1 }
            print("\(ok ? "ok" : "XX") \(text.debugDescription) -> \(screen.debugDescription)\(mid)\(ok ? "" : "  want \(want.debugDescription)")")
        }
        print(failed == 0 ? "all \(cases.count) passed" : "\(failed) of \(cases.count) differ")
        return failed == 0 ? 0 : 1
    }
}
