/// Which modifier gesture converts the last word.
public enum Hotkey: String, Sendable, CaseIterable {
    case rightOption   // tap Right Option on its own
    case doubleShift   // tap Shift twice
    case off
}

/// Recognises a modifier key tapped on its own: pressed and released with
/// nothing else pressed in between. Any key press or click cancels it.
public struct TapDetector: Sendable {
    public var hotkey: Hotkey
    public static let maxHold = 0.5
    public static let doubleGap = 0.45

    private var candidate: (code: UInt16, at: Double)?
    private var lastShiftTap: Double?

    public init(hotkey: Hotkey = .rightOption) {
        self.hotkey = hotkey
    }

    private func relevant(_ code: UInt16) -> Bool {
        switch hotkey {
        case .rightOption: return code == 61
        case .doubleShift: return code == 56 || code == 60
        case .off: return false
        }
    }

    /// A modifier changed. `alone` is true when no other modifier is held.
    /// Returns true when the gesture is complete.
    public mutating func modifier(code: UInt16, down: Bool, alone: Bool, now: Double) -> Bool {
        guard relevant(code) else {
            interrupt()
            return false
        }
        if down {
            candidate = alone ? (code, now) : nil
            return false
        }
        guard let c = candidate, c.code == code, now - c.at <= Self.maxHold else {
            candidate = nil
            return false
        }
        candidate = nil
        switch hotkey {
        case .rightOption:
            return true
        case .doubleShift:
            if let t = lastShiftTap, now - t <= Self.doubleGap {
                lastShiftTap = nil
                return true
            }
            lastShiftTap = now
            return false
        case .off:
            return false
        }
    }

    public mutating func interrupt() {
        candidate = nil
        lastShiftTap = nil
    }
}
