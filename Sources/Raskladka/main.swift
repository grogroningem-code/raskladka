import AppKit
import RaskladkaCore

if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run())
}

// Shows the remember-rule dialog with a sample word, prints the choice, exits.
if CommandLine.arguments.contains("--demo-prompt") {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.activate(ignoringOtherApps: true)
    let s = RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en)
    print(RulePrompt(engine: Engine(keyMap: InputSources().keyMap, dict: SpellWords()), suggestion: s).run()?.encoded ?? "nothing")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
