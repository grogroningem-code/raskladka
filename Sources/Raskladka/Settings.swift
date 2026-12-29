import Foundation
import RaskladkaCore

/// Preferences, kept in UserDefaults.
final class Settings {
    private let d = UserDefaults.standard

    static let defaultExcluded = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        // Virtual machines and remote desktops may ignore typed Unicode text.
        "com.parallels.desktop.console",
        "com.vmware.fusion",
        "com.utmapp.UTM",
        "com.microsoft.rdc.macos",
        "com.microsoft.rdc.osx.beta",
        "com.citrix.receiver.icaviewer.mac",
    ]

    init() {
        d.register(defaults: [
            "enabled": true,
            "autoSwitch": true,
            "backspaceUndo": false,
            "midWord": true,
            "hotkey": Hotkey.rightOption.rawValue,
            "excluded": Self.defaultExcluded,
        ])
    }

    var enabled: Bool {
        get { d.bool(forKey: "enabled") }
        set { d.set(newValue, forKey: "enabled") }
    }

    var autoSwitch: Bool {
        get { d.bool(forKey: "autoSwitch") }
        set { d.set(newValue, forKey: "autoSwitch") }
    }

    /// Switch in the middle of a word once its first letters can't start a word.
    var midWord: Bool {
        get { d.bool(forKey: "midWord") }
        set { d.set(newValue, forKey: "midWord") }
    }

    /// Backspace right after an automatic fix puts the old text back.
    var backspaceUndo: Bool {
        get { d.bool(forKey: "backspaceUndo") }
        set { d.set(newValue, forKey: "backspaceUndo") }
    }

    var hotkey: Hotkey {
        get { Hotkey(rawValue: d.string(forKey: "hotkey") ?? "") ?? .rightOption }
        set { d.set(newValue.rawValue, forKey: "hotkey") }
    }

    var excluded: Set<String> {
        get { Set(d.stringArray(forKey: "excluded") ?? []) }
        set { d.set(newValue.sorted(), forKey: "excluded") }
    }

    /// Exception rules, stored as "prefix:ghb". The first version kept a plain
    /// list of learned words under "never"; those become exact-word rules.
    var rules: [ExceptionRule] {
        get {
            if let stored = d.stringArray(forKey: "rules") {
                return stored.compactMap { ExceptionRule(encoded: $0) }
            }
            return (d.stringArray(forKey: "never") ?? []).compactMap { ExceptionRule(encoded: $0) }
        }
        set {
            d.set(newValue.map(\.encoded), forKey: "rules")
            d.removeObject(forKey: "never")
        }
    }
}
