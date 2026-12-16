import AppKit
import Carbon.HIToolbox

/// Presses keys for you. macOS ignores them until the app is allowed under Accessibility.
enum Keys {
    static let returnKey = CGKeyCode(kVK_Return), space = CGKeyCode(kVK_Space), delete = CGKeyCode(kVK_Delete)
    static let escape = CGKeyCode(kVK_Escape), rightArrow = CGKeyCode(kVK_RightArrow)
    static let digit: [Character: CGKeyCode] = ["1": CGKeyCode(kVK_ANSI_1), "2": CGKeyCode(kVK_ANSI_2), "3": CGKeyCode(kVK_ANSI_3)]

    static var hasAccess: Bool { AXIsProcessTrustedWithOptions(nil) }

    /// Has macOS ask you, if it hasn't yet.
    static func requestAccess() {
        let ask = ["AXTrustedCheckOptionPrompt": kCFBooleanTrue!]
        _ = AXIsProcessTrustedWithOptions(ask as CFDictionary)
    }

    /// Every key from here carries this mark, so the app never reacts to its own.
    private static let mark: Int64 = 0x435442
    private static let keyboard: CGEventSource? = {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = mark
        return source
    }()
    static func isOurs(_ e: CGEvent) -> Bool { e.getIntegerValueField(.eventSourceUserData) == mark }

    /// One half of a key press. `autorepeat` is what a held key sends; `text` overrides what the key types.
    static func key(_ code: CGKeyCode, down: Bool, autorepeat: Bool = false, text: String? = nil) {
        let press = CGEvent(keyboardEventSource: keyboard, virtualKey: code, keyDown: down)
        press?.setIntegerValueField(.keyboardEventAutorepeat, value: autorepeat ? 1 : 0)
        if let letters = text.map({ Array($0.utf16) }) {
            press?.keyboardSetUnicodeString(stringLength: letters.count, unicodeString: letters)
        }
        press?.post(tap: .cghidEventTap)
    }

    static func tap(_ code: CGKeyCode, text: String? = nil) {
        for down in [true, false] { key(code, down: down, text: text) }
    }

    /// Letter by letter, so that it works on any keyboard layout.
    static func type(_ text: String) {
        text.forEach { $0 == " " ? tap(space) : tap(0, text: String($0)) }
    }
}
