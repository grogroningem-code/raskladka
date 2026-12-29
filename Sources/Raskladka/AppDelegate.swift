import AppKit
import Carbon
import RaskladkaCore
import ServiceManagement
import os

let log = Logger(subsystem: "local.raskladka", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let sources = InputSources()
    private let words = SpellWords()
    private var engine: Engine!
    private var keyTap: KeyTap!
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private var promptOpen = false
    private var warnedAboutPermission = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        engine = Engine(keyMap: sources.keyMap, dict: words, rules: settings.rules)
        engine.autoSwitch = settings.autoSwitch
        engine.backspaceUndo = settings.backspaceUndo
        engine.midWord = settings.midWord
        // Status only: whether the word-start lookup works in this app.
        let probe = [("при", Layout.ru), ("ghb", .en)].map { w, l in
            "\(l.rawValue)=\(words.startsWord(w, in: l).map(String.init(describing:)) ?? "nil")"
        }.joined(separator: " ")
        let midOn = settings.midWord ? "on" : "off"
        log.notice("mid-word \(midOn, privacy: .public) lookup \(probe, privacy: .public)")
        engine.onRulesChange = { [weak self] in self?.settings.rules = $0 }
        engine.onSuggest = { [weak self] s in
            log.notice("offer \(s.convert ? "always" : "never", privacy: .public) rule")
            // Called from inside the event tap: show the dialog after it returns.
            DispatchQueue.main.async { self?.offerRule(s) }
        }
        sources.onMapChange = { [weak self] in self?.engine.keyMap = $0 }

        keyTap = KeyTap(engine: engine, sources: sources, settings: settings)
        keyTap.onStopped = { [weak self] in
            // After the event callback returns; startTap keeps trying from there.
            DispatchQueue.main.async { self?.startTap(prompt: false) }
        }
        keyTap.onLayoutSelected = { [weak self] in
            DispatchQueue.main.async { self?.refreshTitle() }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(inputSourceChanged),
            name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately
        )
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(enabledSourcesChanged),
            name: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately
        )

        startTap(prompt: true)
        refreshTitle()
    }

    // MARK: Permission

    private func startTap(prompt: Bool) {
        if prompt {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        let ax = AXIsProcessTrusted()
        let listen = CGPreflightListenEventAccess()
        let post = CGPreflightPostEventAccess()
        let started = keyTap.start()
        if prompt || started || permissionTimer == nil {
            log.notice("tap start=\(started, privacy: .public) ax=\(ax, privacy: .public) listen=\(listen, privacy: .public) post=\(post, privacy: .public)")
        }
        if !started, prompt, !listen {
            // Keyboard taps may also need Input Monitoring on recent macOS.
            _ = CGRequestListenEventAccess()
        }
        if started {
            permissionTimer?.invalidate()
            permissionTimer = nil
            refreshTitle()
            return
        }
        // Not allowed yet: keep trying quietly until the user ticks the box.
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                self?.startTap(prompt: false)
            }
            // macOS shows its own prompt only the first time. If Raskladka is
            // already in the list from an older copy, nothing appears at all, so say it ourselves.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.warnIfStillBlocked()
            }
        }
        refreshTitle()
    }

    private func warnIfStillBlocked() {
        guard !keyTap.isRunning, !warnedAboutPermission else { return }
        warnedAboutPermission = true
        let alert = NSAlert()
        alert.messageText = "Raskladka can't see your typing yet"
        alert.informativeText = """
            Turn on Raskladka in System Settings → Privacy & Security → Accessibility.

            If it is already turned on there, that entry belongs to an older copy of the app \
            and macOS ignores it: select Raskladka, click –, then open Raskladka again and allow it.

            The menu-bar icon shows ⚠︎ until this is done, then EN or RU.
            """
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibility()
        }
    }

    // MARK: Status

    @objc private func inputSourceChanged() {
        engine.inputSourceChanged(to: sources.current(), now: ProcessInfo.processInfo.systemUptime)
        refreshTitle()
    }

    @objc private func enabledSourcesChanged() {
        sources.reload()
        engine.keyMap = sources.keyMap
        engine.reset()
        refreshTitle()
    }

    private func refreshTitle() {
        let title: String
        if !keyTap.isRunning {
            title = "⚠︎"
        } else if !settings.enabled {
            title = "––"
        } else {
            switch sources.current() {
            case .en: title = "EN"
            case .ru: title = "RU"
            case nil: title = "··"
            }
        }
        statusItem.button?.title = title
        statusItem.button?.appearsDisabled = !settings.enabled
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !keyTap.isRunning {
            menu.addItem(item("Allow in Accessibility settings…", #selector(openAccessibility)))
            menu.addItem(.separator())
        }
        for (what, missing) in [("keyboard layout", sources.missing), ("spelling dictionary", words.missing)]
        where !missing.isEmpty {
            let names = missing.map { $0 == .en ? "English" : "Russian" }.joined(separator: ", ")
            let i = NSMenuItem(title: "No \(names) \(what) found", action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
        }

        menu.addItem(item("Enabled", #selector(toggleEnabled), on: settings.enabled))
        menu.addItem(item("Switch layout automatically", #selector(toggleAuto), on: settings.autoSwitch))
        menu.addItem(item("Switch in the middle of a word", #selector(toggleMidWord), on: settings.midWord))
        menu.addItem(item("Backspace right after a fix undoes it", #selector(toggleBackspaceUndo),
                          on: settings.backspaceUndo))

        let hk = NSMenuItem(title: "Convert last word", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (h, label) in [(Hotkey.rightOption, "Tap Right ⌥ Option"),
                           (.doubleShift, "Tap ⇧ Shift twice"),
                           (.off, "Off")] {
            let i = item(label, #selector(pickHotkey(_:)), on: settings.hotkey == h)
            i.representedObject = h.rawValue
            sub.addItem(i)
        }
        hk.submenu = sub
        menu.addItem(hk)

        menu.addItem(.separator())
        if let id = keyTap.frontmostBundleID, id != Bundle.main.bundleIdentifier {
            let name = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ?? id
            let i = item("Don't switch automatically in \(name)", #selector(toggleExcluded(_:)),
                         on: settings.excluded.contains(id))
            i.representedObject = id
            menu.addItem(i)
        }
        let rules = engine.rules
        let ex = NSMenuItem(title: "Word rules (\(rules.count))", action: nil, keyEquivalent: "")
        let exMenu = NSMenu()
        if rules.isEmpty {
            let none = NSMenuItem(title: "None yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            exMenu.addItem(none)
        } else {
            let hint = NSMenuItem(title: "Click one to remove it", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            exMenu.addItem(hint)
            for r in rules.sorted(by: { ($0.convert ? 1 : 0, $0.text) < ($1.convert ? 1 : 0, $1.text) }) {
                let i = item(RulePrompt.describe(r, engine), #selector(removeRule(_:)))
                i.representedObject = r.encoded
                i.indentationLevel = 1
                exMenu.addItem(i)
            }
        }
        exMenu.addItem(.separator())
        exMenu.addItem(item("Add a word never to switch…", #selector(addRule)))
        exMenu.addItem(item("Add a word always to switch…", #selector(addAlwaysRule)))
        let clear = item("Remove all", #selector(forgetLearned))
        clear.isEnabled = !rules.isEmpty
        exMenu.addItem(clear)
        ex.submenu = exMenu
        menu.addItem(ex)

        menu.addItem(.separator())
        menu.addItem(item("Open at login", #selector(toggleLogin),
                          on: SMAppService.mainApp.status == .enabled))
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info["CFBundleVersion"] as? String ?? "0"
        let v = NSMenuItem(title: "Raskladka \(version) (\(build))", action: nil, keyEquivalent: "")
        v.isEnabled = false
        menu.addItem(v)
        menu.addItem(item("Quit Raskladka", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, on: Bool? = nil, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        if let on { i.state = on ? .on : .off }
        return i
    }

    @objc private func openAccessibility() {
        startTap(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        engine.reset()
        refreshTitle()
    }

    @objc private func toggleMidWord() {
        settings.midWord.toggle()
        engine.midWord = settings.midWord
    }

    @objc private func toggleBackspaceUndo() {
        settings.backspaceUndo.toggle()
        engine.backspaceUndo = settings.backspaceUndo
    }

    @objc private func toggleAuto() {
        settings.autoSwitch.toggle()
        engine.autoSwitch = settings.autoSwitch
    }

    @objc private func pickHotkey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let h = Hotkey(rawValue: raw) else { return }
        settings.hotkey = h
        keyTap.detector = TapDetector(hotkey: h)
    }

    @objc private func toggleExcluded(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var ex = settings.excluded
        if ex.contains(id) { ex.remove(id) } else { ex.insert(id) }
        settings.excluded = ex
    }

    @objc private func forgetLearned() {
        engine.forget()
    }

    @objc private func removeRule(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String, let r = ExceptionRule(encoded: s) else { return }
        engine.removeRule(r)
    }

    @objc private func addRule() {
        DispatchQueue.main.async { self.offerRule(nil) }
    }

    @objc private func addAlwaysRule() {
        DispatchQueue.main.async { self.offerRule(nil, convert: true) }
    }

    /// Opens the rule dialog in front, then gives focus back to the app the user was in.
    private func offerRule(_ suggestion: RuleSuggestion?, convert: Bool = false) {
        guard !promptOpen else { return }
        promptOpen = true
        keyTap.paused = true
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let rule = RulePrompt(engine: engine, suggestion: suggestion, convert: convert).run()
        log.notice("rule dialog closed: \(rule == nil ? "nothing saved" : (rule!.convert ? "always rule saved" : "never rule saved"), privacy: .public)")
        keyTap.paused = false
        promptOpen = false
        engine.reset()
        if let rule { engine.addRule(rule) }
        if let previous, previous.bundleIdentifier != Bundle.main.bundleIdentifier {
            previous.activate()
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
