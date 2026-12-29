import AppKit
import RaskladkaCore

/// Holds the focus when the dialog opens by itself, so the letters and Return
/// someone is still typing into another app do nothing here.
private final class QuietStack: NSStackView {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {}
}

/// The word-rule dialog. "Never switch": offered after the same conversion was
/// put back twice. "Always switch": offered after the same word was switched by
/// hand twice. Both can be added from the menu too.
final class RulePrompt: NSObject, NSTextFieldDelegate {
    private let suggestion: RuleSuggestion?
    private let convert: Bool
    private let engine: Engine
    private var kind: ExceptionRule.Kind = .exact
    private var radios: [NSButton] = []
    private let field = NSTextField()
    private let check = NSTextField(wrappingLabelWithString: "")

    static let labels: [(ExceptionRule.Kind, String)] = [
        (.exact, "Exactly this word"),
        (.prefix, "Words starting with"),
        (.suffix, "Words ending with"),
        (.contains, "Words containing"),
    ]

    init(engine: Engine, suggestion: RuleSuggestion?, convert: Bool = false) {
        self.engine = engine
        self.suggestion = suggestion
        self.convert = suggestion?.convert ?? convert
    }

    /// Shows the dialog; returns the rule to save, or nil.
    func run() -> ExceptionRule? {
        let alert = NSAlert()
        if let s = suggestion, s.convert {
            alert.messageText = "Always switch “\(s.typed)” to “\(s.converted)”?"
            alert.informativeText = "You switched “\(s.typed)” to “\(s.converted)” by hand twice. "
                + "Raskladka can do it for you when you press Space, for this word or words like it."
        } else if let s = suggestion {
            alert.messageText = "Stop changing “\(s.typed)”?"
            alert.informativeText = "You changed “\(s.typed)” back from “\(s.converted)” twice. "
                + "Raskladka can leave it, or words like it, as you type them."
        } else if convert {
            alert.messageText = "Always switch a word"
            alert.informativeText = "Words that match are always switched to the other layout when you press Space. "
                + "Type the word you want, or what comes out in the wrong layout: “привет” or “ghbdtn”."
        } else {
            alert.messageText = "Add an exception"
            alert.informativeText = "Words that match are never converted automatically. "
                + "Type the letters the way you type the word, in its own layout."
        }
        alert.addButton(withTitle: "Remember")
        alert.addButton(withTitle: suggestion == nil ? "Cancel" : "Not now")

        if suggestion != nil {
            // Opened in the middle of typing: nothing is saved by a stray Return.
            alert.buttons[0].keyEquivalent = ""
            alert.buttons[1].keyEquivalent = "\u{1b}"
        }

        let stack = QuietStack()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        for (i, (k, label)) in Self.labels.enumerated() {
            let b = NSButton(radioButtonWithTitle: label, target: self, action: #selector(pick(_:)))
            b.tag = i
            b.state = k == kind ? .on : .off
            radios.append(b)
            stack.addArrangedSubview(b)
        }
        field.stringValue = suggestion?.typed.lowercased() ?? ""
        field.placeholderString = "letters"
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        stack.addArrangedSubview(field)
        check.textColor = .secondaryLabelColor
        check.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        check.stringValue = "\n\n\n"    // room for four lines
        stack.addArrangedSubview(check)
        check.widthAnchor.constraint(equalToConstant: 320).isActive = true
        stack.setFrameSize(stack.fittingSize)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = suggestion == nil ? field : stack
        refresh()
        // macOS 14+ may refuse to bring a background app forward; float the
        // dialog so it shows above the app you were typing in anyway.
        alert.window.level = .floating

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return rule()
    }

    /// The rule as set up in the dialog; nil when no letters are entered.
    private func rule() -> ExceptionRule? {
        var text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // Entered by hand: the wanted word may be given instead of the typed one.
        if convert, suggestion == nil { text = engine.alwaysText(text) }
        return text.isEmpty ? nil : ExceptionRule(kind, text, convert: convert)
    }

    @objc private func pick(_ sender: NSButton) {
        kind = Self.labels[sender.tag].0
        for r in radios { r.state = r == sender ? .on : .off }
        refresh()
    }

    func controlTextDidChange(_ obj: Notification) {
        refresh()
    }

    /// Says what the rule as set up does, whether it covers the word that
    /// started this, and which saved rules it takes the place of.
    private func refresh() {
        guard let rule = rule() else {
            check.stringValue = suggestion == nil ? "" : "Type some letters"
            return
        }
        var lines = [Self.describe(rule, engine)]
        if let word = suggestion?.typed, !rule.matches(word) {
            lines.append("⚠︎ Does not cover “\(word)”")
        }
        let old = engine.replaced(by: rule)
        if engine.rules.contains(rule) {
            lines.append("You already have this rule")
        } else if !old.isEmpty {
            lines.append("Replaces: " + old.map { Self.describe($0, engine) }.joined(separator: "; "))
        }
        check.preferredMaxLayoutWidth = 320
        check.stringValue = lines.joined(separator: "\n")
    }

    /// How a rule reads in the menu.
    static func describe(_ r: ExceptionRule, _ engine: Engine) -> String {
        let what: String
        switch r.kind {
        case .exact: what = "“\(r.text)”"
        case .prefix: what = "words starting with “\(r.text)”"
        case .suffix: what = "words ending with “\(r.text)”"
        case .contains: what = "words containing “\(r.text)”"
        }
        guard r.convert else { return "Never switch " + what }
        guard let to = engine.flip(r.text) else { return "Always switch " + what }
        return "Always switch " + what + (r.kind == .exact ? " to “\(to)”" : " (“\(to)”)")
    }
}
