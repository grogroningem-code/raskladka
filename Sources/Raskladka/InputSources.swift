import Carbon
import Foundation
import RaskladkaCore

// Carbon has a KeyMap type of its own.
typealias LayoutMap = RaskladkaCore.KeyMap

/// The enabled English and Russian keyboard layouts, and their key maps.
///
/// If you have several of one language (ABC and U.S., or Russian and
/// Russian – PC), the one you switch to is the one used from then on.
final class InputSources {
    private(set) var keyMap = LayoutMap()
    private var sources: [Layout: TISInputSource] = [:]
    private var ids: [Layout: String] = [:]
    var onMapChange: ((LayoutMap) -> Void)?

    var missing: [Layout] { Layout.allCases.filter { sources[$0] == nil } }

    init() {
        reload()
    }

    func reload() {
        sources = [:]
        ids = [:]
        keyMap = LayoutMap()
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }
        // Prefer the one in use, then the first in the list.
        let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        var ordered = list
        if let c = current { ordered.insert(c, at: 0) }
        for src in ordered {
            guard isLayout(src), let lang = language(of: src), sources[lang] == nil else { continue }
            adopt(src, as: lang)
        }
    }

    /// The layout macOS is typing in now, or nil for any other language.
    func current() -> Layout? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let lang = language(of: src) else { return nil }
        if let id = string(src, kTISPropertyInputSourceID), ids[lang] != id, isLayout(src) {
            adopt(src, as: lang)
        }
        return sources[lang] == nil ? nil : lang
    }

    func select(_ layout: Layout) {
        if let s = sources[layout] {
            TISSelectInputSource(s)
        }
    }

    private func adopt(_ src: TISInputSource, as lang: Layout) {
        let table = Self.table(for: src)
        guard !table.isEmpty else { return }
        sources[lang] = src
        ids[lang] = string(src, kTISPropertyInputSourceID)
        keyMap.set(lang, table)
        onMapChange?(keyMap)
    }

    private func isLayout(_ src: TISInputSource) -> Bool {
        string(src, kTISPropertyInputSourceType) == (kTISTypeKeyboardLayout as String)
    }

    private func language(of src: TISInputSource) -> Layout? {
        guard let p = TISGetInputSourceProperty(src, kTISPropertyInputSourceLanguages) else { return nil }
        let langs = Unmanaged<CFArray>.fromOpaque(p).takeUnretainedValue() as? [String] ?? []
        guard let first = langs.first else { return nil }
        if first.hasPrefix("ru") { return .ru }
        if first.hasPrefix("en") { return .en }
        return nil
    }

    private func string(_ src: TISInputSource, _ key: CFString) -> String? {
        guard let p = TISGetInputSourceProperty(src, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    /// Reads every key, plain and with Shift, from the layout's Unicode key table.
    private static func table(for src: TISInputSource) -> [UInt16: LayoutMap.Entry] {
        guard let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        let skip: Set<UInt16> = [36, 48, 49, 51, 53, 76, 117]
        let kbdType = UInt32(LMGetKbdType())
        let shiftMod = UInt32((shiftKey >> 8) & 0xFF)
        var table: [UInt16: LayoutMap.Entry] = [:]

        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            func translate(_ code: UInt16, _ mods: UInt32) -> Character? {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    base, code, UInt16(kUCKeyActionDown), mods, kbdType,
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars
                )
                guard status == noErr, length > 0 else { return nil }
                let s = String(utf16CodeUnits: chars, count: length)
                guard s.count == 1, let c = s.first, !c.isWhitespace,
                      !c.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
                else { return nil }
                return c
            }
            for code in UInt16(0)..<128 where !skip.contains(code) {
                let plain = translate(code, 0)
                let shifted = translate(code, shiftMod)
                if plain != nil || shifted != nil {
                    table[code] = LayoutMap.Entry(plain: plain, shifted: shifted)
                }
            }
        }
        return table
    }
}
