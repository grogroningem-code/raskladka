import AppKit
import Carbon
import RaskladkaCore

/// Watches the keyboard through a Quartz event tap, feeds the engine, and
/// carries out its corrections.
///
/// Corrections are posted with `tapPostEvent` from inside the callback, so they
/// enter the event stream right after this tap and ahead of any key the user
/// has already typed: a fast typist cannot get their next letter in between
/// the backspaces and the corrected word.
final class KeyTap {
    let engine: Engine
    let sources: InputSources
    let settings: Settings
    var detector: TapDetector
    var onLayoutSelected: (() -> Void)?
    /// The permission was taken away while running; the tap is gone.
    var onStopped: (() -> Void)?
    /// Set while our own dialog is open: its typing is not watched.
    var paused = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let eventSource = CGEventSource(stateID: .privateState)
    private static let marker: Int64 = 0x5241_534B // "RASK"
    private var frontmost: String?

    init(engine: Engine, sources: InputSources, settings: Settings) {
        self.engine = engine
        self.sources = sources
        self.settings = settings
        self.detector = TapDetector(hotkey: settings.hotkey)
        engine.isGlued = { typed in Self.glued(before: typed) }
        engine.onMidWordSkip = { why in log.debug("mid-word skipped: \(why, privacy: .public)") }
        frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontmost = app?.bundleIdentifier
            self?.engine.leave()
        }
    }

    var isRunning: Bool { tap != nil }
    var frontmostBundleID: String? { frontmost }

    /// Creates the tap. Fails until the app has Accessibility permission.
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: keyTapCallback,
            userInfo: refcon
        ) else { return false }
        tap = port
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    /// Returns true to swallow the event.
    fileprivate func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            log.notice("tap disabled by \(type == .tapDisabledByTimeout ? "timeout" : "user input", privacy: .public), re-enabling")
            engine.reset()
            // Re-enabling without permission can block the keyboard: let go instead.
            guard AXIsProcessTrusted() else {
                stop()
                onStopped?()
                return false
            }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            detector.interrupt()
            engine.reset()   // keeps a just-erased word: the click may be the layout menu
            return false
        case .scrollWheel:
            detector.interrupt()   // Option + scroll is not a tap
            return false
        default:
            break
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return false }
        guard settings.enabled else { return false }
        if paused || frontmost == Bundle.main.bundleIdentifier {
            engine.reset()
            return false
        }
        if type == .flagsChanged { return handleModifier(proxy: proxy, event: event) }
        if type == .keyDown { return handleKey(proxy: proxy, event: event) }
        return false
    }

    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func autoAllowed() -> Bool {
        guard settings.autoSwitch else { return false }
        if let id = frontmost, settings.excluded.contains(id) { return false }
        return true
    }

    private func handleKey(proxy: CGEventTapProxy, event: CGEvent) -> Bool {
        detector.interrupt()
        if IsSecureEventInputEnabled() {
            engine.reset()
            return false
        }
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let key: Key
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if code == 51, flags.contains(.maskAlternate),
           !flags.contains(.maskCommand), !flags.contains(.maskControl), !repeated {
            key = .deleteWord
        } else if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
            key = .reset
        } else if repeated, code != 51 {
            // Held keys may open the accent picker, or repeat a character the
            // screen shows differently: stop tracking this word.
            let moves: Set<UInt16> = [49, 36, 76, 48, 53, 117, 115, 119, 116, 121, 123, 124, 125, 126, 114]
            key = moves.contains(code) ? .reset : .held
        } else {
            switch code {
            case 49: key = .space
            case 36, 76: key = .enter
            case 51: key = .backspace
            // Tab, Esc, forward delete, Home, End, Page Up/Down, arrows, Help
            case 48, 53, 117, 115, 119, 116, 121, 123, 124, 125, 126, 114: key = .reset
            default:
                key = .char(code: code, shift: flags.contains(.maskShift), caps: flags.contains(.maskAlphaShift))
            }
        }
        let started = now()
        let layout = sources.current()
        let allowed = autoAllowed()
        let verdict = engine.keyDown(key, layout: layout, autoAllowed: allowed, now: started)
        if key == .space || key == .enter {
            // Status only, never the text typed.
            let ms = (now() - started) * 1000
            let kind: String
            switch verdict {
            case .pass: kind = "pass"
            case .passAs: kind = "forced"
            case .replace: kind = "converted"
            }
            log.debug("boundary \(kind, privacy: .public) layout=\(layout?.rawValue ?? "none", privacy: .public) app=\(self.frontmost ?? "?", privacy: .public) auto=\(allowed, privacy: .public) \(String(format: "%.1f", ms), privacy: .public)ms")
        }
        if case .char = key, case .replace = verdict {
            // Status only, never the text typed.
            let ms = (now() - started) * 1000
            log.debug("mid-word switch layout=\(layout?.rawValue ?? "none", privacy: .public) app=\(self.frontmost ?? "?", privacy: .public) \(String(format: "%.1f", ms), privacy: .public)ms")
        }
        switch verdict {
        case .pass:
            return false
        case let .passAs(c):
            let u = Array(String(c).utf16)
            event.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            return false
        case let .replace(actions):
            perform(actions, proxy: proxy, boundary: event)
            return true
        }
    }

    /// Asks the focused text field, through Accessibility, whether `typed`, just
    /// before the caret, follows a letter, a digit, "@" or "#". nil when the app
    /// does not say (many Electron and web views) or has not caught up with the
    /// typing yet, with a 50 ms limit.
    private static func glued(before typed: String) -> Bool? {
        let n = typed.utf16.count
        // Asked only for the first word after a click or app switch; capped so a
        // slow app (Electron, browsers) delays that one Space by at most ~50 ms.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.025)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        let element = f as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.025)
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rv = rangeValue, CFGetTypeID(rv) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(rv as! AXValue, .cfRange, &range), range.length == 0 else { return nil }
        let at = range.location - n - 1
        if at < 0 { return range.location - n == 0 ? false : nil }
        var probe = CFRange(location: at, length: n + 1)
        guard let pv = AXValueCreate(.cfRange, &probe) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, pv, &out) == .success,
              let s = out as? String, let c = s.first else { return nil }
        // An app a key behind would answer about the end of the previous word.
        // Smart quotes and auto-capitals are the app's doing, not a mismatch.
        func plain(_ s: some StringProtocol) -> String {
            String(s.lowercased().map { "“”„«»".contains($0) ? "\"" : "‘’".contains($0) ? "'" : $0 })
        }
        guard plain(s.dropFirst()) == plain(typed) else { return nil }
        return c.isLetter || c.isNumber || c == "@" || c == "#"
    }

    /// Device-dependent modifier bits (NX_DEVICE*KEYMASK), by key code.
    private static let modifierBits: [UInt16: UInt64] = [
        56: 0x02, 60: 0x04,     // left / right Shift
        59: 0x01, 62: 0x2000,   // left / right Control
        58: 0x20, 61: 0x40,     // left / right Option
        55: 0x08, 54: 0x10,     // left / right Command
    ]

    private func handleModifier(proxy: CGEventTapProxy, event: CGEvent) -> Bool {
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let raw = event.flags.rawValue
        guard let bit = Self.modifierBits[code] else {
            detector.interrupt()   // Caps Lock, Fn
            return false
        }
        let down = raw & bit != 0
        let others = Self.modifierBits.contains { $0.key != code && raw & $0.value != 0 }
        guard detector.modifier(code: code, down: down, alone: !others, now: now()) else { return false }
        if IsSecureEventInputEnabled() { return false }
        let actions = engine.hotkey(layout: sources.current(), autoAllowed: autoAllowed(), now: now())
        let did = actions.isEmpty ? "nothing (layout unknown)"
            : actions.contains { if case .type = $0 { return true }; return false } ? "converted" : "switched layout"
        log.debug("hotkey \(did, privacy: .public) app=\(self.frontmost ?? "?", privacy: .public)")
        perform(actions, proxy: proxy, boundary: nil)
        return false
    }

    private func perform(_ actions: [Action], proxy: CGEventTapProxy, boundary: CGEvent?) {
        for action in actions {
            switch action {
            case let .deleteBack(n):
                for _ in 0..<n {
                    post(keyCode: 51, text: nil, proxy: proxy)
                }
            case let .type(text):
                for ch in text {
                    post(keyCode: 0, text: String(ch), proxy: proxy)
                }
            case .repostBoundary:
                if let copy = boundary?.copy() {
                    copy.setIntegerValueField(.eventSourceUserData, value: Self.marker)
                    copy.tapPostEvent(proxy)
                }
            case let .select(layout):
                sources.select(layout)
                onLayoutSelected?()
            }
        }
    }

    private func post(keyCode: CGKeyCode, text: String?, proxy: CGEventTapProxy) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: down) else { continue }
            e.flags = []
            if let text {
                let u = Array(text.utf16)
                e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            }
            e.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            e.tapPostEvent(proxy)
        }
    }
}

private func keyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue()
    // The tap's run-loop source is on the main run loop, so this is the main thread.
    let swallow = tap.handle(proxy: proxy, type: type, event: event)
    return swallow ? nil : Unmanaged.passUnretained(event)
}
