import AppKit
import Carbon.HIToolbox
import SwiftUI

struct BrowserKeyBinding: Codable, Hashable {
    struct Modifiers: OptionSet, Codable, Hashable {
        let rawValue: UInt8

        static let command = Self(rawValue: 1 << 0)
        static let option = Self(rawValue: 1 << 1)
        static let control = Self(rawValue: 1 << 2)
        static let shift = Self(rawValue: 1 << 3)

        init(rawValue: UInt8) { self.rawValue = rawValue }

        init(_ flags: NSEvent.ModifierFlags) {
            self = []
            if flags.contains(.command) { insert(.command) }
            if flags.contains(.option) { insert(.option) }
            if flags.contains(.control) { insert(.control) }
            if flags.contains(.shift) { insert(.shift) }
        }

        private static let symbols: [(Self, String, SwiftUI.EventModifiers)] = [
            (.control, "⌃", .control), (.option, "⌥", .option),
            (.shift, "⇧", .shift), (.command, "⌘", .command)
        ]

        var display: String {
            Self.symbols.filter { contains($0.0) }.map(\.1).joined()
        }

        var swiftUI: SwiftUI.EventModifiers {
            Self.symbols.reduce(into: []) { result, item in
                if contains(item.0) { result.insert(item.2) }
            }
        }

        var switcherHold: Self {
            if contains(.control) { return .control }
            if contains(.option) { return .option }
            if contains(.command) { return .command }
            return []
        }
    }

    let key: String
    let modifiers: Modifiers

    init(_ key: String, _ modifiers: Modifiers = .command) {
        self.key = key
        self.modifiers = modifiers
    }

    @MainActor
    init?(event: NSEvent) {
        let flags = Modifiers(event.modifierFlags)
        guard !flags.switcherHold.isEmpty || Self.functionKeyNumber(event.charactersIgnoringModifiers ?? "") != nil
        else { return nil }
        let applying: NSEvent.ModifierFlags = flags.contains(.command) ? .command : []
        let characters = (event.characters(byApplyingModifiers: applying) ?? "").lowercased()
        let translated: String
        switch event.keyCode {
        case 36, 76: translated = String(KeyEquivalent.return.character)
        case 48: translated = String(KeyEquivalent.tab.character)
        case 51: translated = String(KeyEquivalent.delete.character)
        default:
            translated = Self.isSupportedKey(characters)
                ? characters
                : Self.asciiKeyboardCharacter(for: event.keyCode) ?? characters
        }
        guard Self.isSupportedKey(translated) else { return nil }
        self.init(translated, flags)
    }

    private static let specialKeys: [String: String] = [
        String(KeyEquivalent.leftArrow.character): "←",
        String(KeyEquivalent.rightArrow.character): "→",
        String(KeyEquivalent.upArrow.character): "↑",
        String(KeyEquivalent.downArrow.character): "↓",
        String(KeyEquivalent.tab.character): "⇥",
        String(KeyEquivalent.return.character): "↩",
        String(KeyEquivalent.delete.character): "⌫",
        String(KeyEquivalent.deleteForward.character): "⌦",
        String(KeyEquivalent.home.character): "↖",
        String(KeyEquivalent.end.character): "↘",
        String(KeyEquivalent.pageUp.character): "⇞",
        String(KeyEquivalent.pageDown.character): "⇟",
        String(KeyEquivalent.escape.character): "⎋",
        " ": "␣"
    ]

    private static func functionKeyNumber(_ key: String) -> Int? {
        guard let scalar = key.unicodeScalars.first, key.unicodeScalars.count == 1,
              (UInt32(NSF1FunctionKey)...UInt32(NSF20FunctionKey)).contains(scalar.value)
        else { return nil }
        return Int(scalar.value) - NSF1FunctionKey + 1
    }

    private static func isSupportedKey(_ key: String) -> Bool {
        if specialKeys[key] != nil || functionKeyNumber(key) != nil { return true }
        guard let scalar = key.unicodeScalars.first, key.unicodeScalars.count == 1 else { return false }
        return (33...126).contains(scalar.value)
    }

    // For layouts such as Russian, use the user's active Latin layout for the
    // same key. Command layers built into a layout take precedence.
    @MainActor
    private static func asciiKeyboardCharacter(for keyCode: UInt16) -> String? {
        let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, characters.count, &length, &characters
        )
        guard status == noErr else { return nil }
        return String(decoding: characters.prefix(length), as: UTF16.self).lowercased()
    }

    var display: String {
        let name = Self.specialKeys[key]
            ?? Self.functionKeyNumber(key).map { "F\($0)" }
            ?? key.uppercased()
        return modifiers.display + name
    }

    var keyboardShortcut: KeyboardShortcut? {
        guard let character = key.first, key.count == 1 else { return nil }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: modifiers.swiftUI, localization: .custom)
    }

    var isAssignable: Bool {
        guard Self.isSupportedKey(key), key != String(KeyEquivalent.escape.character),
              modifiers.rawValue & ~UInt8(0b1111) == 0 else { return false }
        return !modifiers.switcherHold.isEmpty || Self.functionKeyNumber(key) != nil
    }

    var isReserved: Bool {
        Self.reserved.contains(self)
    }

    private static let reserved: Set<Self> = {
        let command = ["a", "c", "h", "m", "q", "v", "x", "z", "p"].map { Self($0) }
        return Set(command + [
            Self("z", [.command, .shift]), Self("v", [.command, .option, .shift]),
            Self("h", [.command, .option]), Self("m", [.command, .option]),
            Self("w", [.command, .option]),
            Self("q", [.command, .option, .shift]), Self("q", [.command, .control]),
            Self("f", [.command, .control]), Self(" ", .command),
            Self(" ", [.command, .option]), Self(" ", .control), Self(" ", [.control, .option]),
            Self(" ", [.command, .control]), Self(String(KeyEquivalent.tab.character), .command),
            Self(String(KeyEquivalent.tab.character), [.command, .shift])
        ])
    }()
}
