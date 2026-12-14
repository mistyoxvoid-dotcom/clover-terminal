// Tradoor Terminal — Clover Terminal changes.
// Copyright © 2026 Clover Terminal contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

import AppKit
import Carbon

/// A system-wide shortcut that shows or hides the Clover Terminal window
/// (feature 5). Uses Carbon `RegisterEventHotKey`: no Accessibility
/// permission is needed, and the app sees the key while it is hidden, in
/// the background, or on another Space, because the registration is
/// system-wide, not tied to this app's windows.
final class GlobalHotkey {
    /// One keyboard combination: a virtual key code plus modifier flags.
    /// A live combination stores NSEvent flags; a value stored before
    /// that rule holds Carbon bits and is converted on read (see
    /// `normalizedModifiers`).
    struct Combination: Equatable {
        var keyCode: UInt32
        var modifiers: UInt32 // NSEvent flags when live; legacy Carbon bits are converted on read

        static let `default` = Combination(keyCode: 8, modifiers: 786_432) // Control+Option+C, NSEvent flags

        var isValid: Bool {
            // At least one modifier and a real key. Escape (53) is refused
            // as a recording: it cancels dialogs and is hard to use again.
            keyCode != UInt32(kVK_Escape) && modifiers != 0
        }

        var display: String {
            var text = ""
            if modifiers & (1 << 18) != 0 { text += "⌃" }
            if modifiers & (1 << 19) != 0 { text += "⌥" }
            if modifiers & (1 << 20) != 0 { text += "⌘" }
            if modifiers & (1 << 17) != 0 { text += "⇧" }
            text += Self.keyName(for: keyCode)
            return text
        }

        static func keyName(for code: UInt32) -> String {
            switch code {
            case UInt32(kVK_ANSI_C): return "C"
            case UInt32(kVK_ANSI_A): return "A"
            case UInt32(kVK_ANSI_B): return "B"
            case UInt32(kVK_ANSI_D): return "D"
            case UInt32(kVK_ANSI_E): return "E"
            case UInt32(kVK_ANSI_F): return "F"
            case UInt32(kVK_ANSI_G): return "G"
            case UInt32(kVK_ANSI_H): return "H"
            case UInt32(kVK_ANSI_I): return "I"
            case UInt32(kVK_ANSI_J): return "J"
            case UInt32(kVK_ANSI_K): return "K"
            case UInt32(kVK_ANSI_L): return "L"
            case UInt32(kVK_ANSI_M): return "M"
            case UInt32(kVK_ANSI_N): return "N"
            case UInt32(kVK_ANSI_O): return "O"
            case UInt32(kVK_ANSI_P): return "P"
            case UInt32(kVK_ANSI_Q): return "Q"
            case UInt32(kVK_ANSI_R): return "R"
            case UInt32(kVK_ANSI_S): return "S"
            case UInt32(kVK_ANSI_T): return "T"
            case UInt32(kVK_ANSI_U): return "U"
            case UInt32(kVK_ANSI_V): return "V"
            case UInt32(kVK_ANSI_W): return "W"
            case UInt32(kVK_ANSI_X): return "X"
            case UInt32(kVK_ANSI_Y): return "Y"
            case UInt32(kVK_ANSI_Z): return "Z"
            case UInt32(kVK_ANSI_0): return "0"
            case UInt32(kVK_ANSI_1): return "1"
            case UInt32(kVK_ANSI_2): return "2"
            case UInt32(kVK_ANSI_3): return "3"
            case UInt32(kVK_ANSI_4): return "4"
            case UInt32(kVK_ANSI_5): return "5"
            case UInt32(kVK_ANSI_6): return "6"
            case UInt32(kVK_ANSI_7): return "7"
            case UInt32(kVK_ANSI_8): return "8"
            case UInt32(kVK_ANSI_9): return "9"
            case UInt32(kVK_Space): return "Space"
            case UInt32(kVK_Return): return "Return"
            case UInt32(kVK_Tab): return "Tab"
            case UInt32(kVK_Delete): return "Delete"
            case UInt32(kVK_Home): return "Home"
            case UInt32(kVK_End): return "End"
            case UInt32(kVK_PageUp): return "Page Up"
            case UInt32(kVK_PageDown): return "Page Down"
            case UInt32(kVK_LeftArrow): return "←"
            case UInt32(kVK_RightArrow): return "→"
            case UInt32(kVK_UpArrow): return "↑"
            case UInt32(kVK_DownArrow): return "↓"
            case UInt32(kVK_F1): return "F1"
            case UInt32(kVK_F2): return "F2"
            case UInt32(kVK_F3): return "F3"
            case UInt32(kVK_F4): return "F4"
            case UInt32(kVK_F5): return "F5"
            case UInt32(kVK_F6): return "F6"
            case UInt32(kVK_F7): return "F7"
            case UInt32(kVK_F8): return "F8"
            case UInt32(kVK_F9): return "F9"
            case UInt32(kVK_F10): return "F10"
            case UInt32(kVK_F11): return "F11"
            case UInt32(kVK_F12): return "F12"
            default: return "Key \(code)"
            }
        }
        /// Carbon modifier bits for RegisterEventHotKey. A combination stores
        /// NSEvent flags; this is the single conversion point.
        var carbonModifiers: UInt32 { Self.carbonModifiers(fromNS: modifiers) }

        /// NSEvent flags -> Carbon bits (control/option/command/shift).
        static func carbonModifiers(fromNS raw: UInt32) -> UInt32 {
            var m: UInt32 = 0
            if raw & (1 << 18) != 0 { m |= UInt32(controlKey) }
            if raw & (1 << 19) != 0 { m |= UInt32(optionKey) }
            if raw & (1 << 20) != 0 { m |= UInt32(cmdKey) }
            if raw & (1 << 17) != 0 { m |= UInt32(shiftKey) }
            return m
        }

        /// Carbon bits -> NSEvent flags. Used only to read a shortcut
        /// saved before modifier storage moved to NSEvent flags
        /// (the old recorder stored Carbon bits: control 4096,
        /// option 2048, command 256, shift 512).
        static func nsModifiers(fromCarbon raw: UInt32) -> UInt32 {
            var m: UInt32 = 0
            if raw & UInt32(controlKey) != 0 { m |= 1 << 18 }
            if raw & UInt32(optionKey) != 0 { m |= 1 << 19 }
            if raw & UInt32(cmdKey) != 0 { m |= 1 << 20 }
            if raw & UInt32(shiftKey) != 0 { m |= 1 << 17 }
            return m
        }

        /// Read a stored modifier number in either domain. Values stored
        /// since the flag change use NSEvent bits (1<<17...1<<20); values
        /// stored before use Carbon bits. The two domains never overlap
        /// for the four keys, so one test tells them apart: any NSEvent
        /// modifier bit means NSEvent; otherwise treat it as Carbon bits.
        static func normalizedModifiers(_ raw: UInt32) -> UInt32 {
            let nsBits = (1 << 17 | 1 << 18 | 1 << 19 | 1 << 20) as UInt32
            if raw & nsBits != 0 { return raw }
            return nsModifiers(fromCarbon: raw)
        }
    }

    /// The stored combination: the default until the user records one
    /// (or disables it, which stores enabled=false). Modifiers are stored
    /// as NSEvent-style flags (what the recorder sees), never as Carbon
    /// bits: the recorder and `display` both read NSEvent flags, and the
    /// one conversion to Carbon happens at registration. A value saved
    /// before that rule (Carbon bits) is converted on read, so an old
    /// shortcut still works and shows its symbols.
    static var stored: Combination? {
        if SettingsStore.has(SettingsStore.Key.hotkeyEnabled) {
            guard SettingsStore.bool(SettingsStore.Key.hotkeyEnabled) else { return nil }
        }
        if SettingsStore.has(SettingsStore.Key.hotkeyKeyCode),
           SettingsStore.has(SettingsStore.Key.hotkeyModifiers) {
            let combo = Combination(
                keyCode: UInt32(SettingsStore.int(SettingsStore.Key.hotkeyKeyCode)),
                modifiers: Combination.normalizedModifiers(
                    UInt32(SettingsStore.int(SettingsStore.Key.hotkeyModifiers))))
            return combo.isValid ? combo : .default
        }
        return .default
    }

    static func save(_ combo: Combination?) {
        if let combo {
            SettingsStore.set(true, SettingsStore.Key.hotkeyEnabled)
            SettingsStore.set(Int(combo.keyCode), SettingsStore.Key.hotkeyKeyCode)
            SettingsStore.set(Int(combo.modifiers), SettingsStore.Key.hotkeyModifiers)
        } else {
            SettingsStore.set(false, SettingsStore.Key.hotkeyEnabled)
        }
    }

    /// Called on the main queue when the shortcut fires.
    var onFire: (() -> Void)?
    /// Set when registering with the system failed (conflict): the shortcut
    /// is probably already taken by another app or a system shortcut.
    var onRegistrationFailed: ((Combination) -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var combination: Combination?

    var isRegistered: Bool { hotKeyRef != nil }
    var currentCombination: Combination? { combination }

    func start() {
        installHandlerOnce()
        reregister()
    }

    /// Re-read the stored combination and register it. Safe to call after
    /// every Preferences change.
    func reregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        combination = Self.stored
        guard let combo = combination else { return }
        let id = EventHotKeyID(signature: OSType(0x434C5652), id: 1) // 'CLVR'
        let status = RegisterEventHotKey(
            combo.keyCode, combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            hotKeyRef = nil
            onRegistrationFailed?(combo)
        }
    }

    func stop() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    deinit { stop() }

    private func installHandlerOnce() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                let err = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                guard err == noErr, pressed.signature == OSType(0x434C5652), pressed.id == 1
                else { return OSStatus(eventNotHandledErr) }
                let me = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { me.onFire?() }
                return noErr
            },
            1, &spec, selfPtr, &eventHandler)
        if status != noErr { eventHandler = nil }
    }
}

/// Text field that records one shortcut: press keys, it stores them.
/// Escape cancels. Delete with no keys is ignored; use Disable instead.
final class HotkeyRecorderField: NSTextField {
    var onRecorded: ((GlobalHotkey.Combination?) -> Void)?
    private(set) var isRecording = false

    override var acceptsFirstResponder: Bool { true }

    func beginRecording() {
        isRecording = true
        stringValue = "Press the new shortcut… (Esc cancels)"
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }
        if event.keyCode == UInt16(kVK_Escape) {
            cancelRecording()
            return
        }
        var mods: UInt32 = 0
        if event.modifierFlags.contains(.control) { mods |= 1 << 18 }
        if event.modifierFlags.contains(.option) { mods |= 1 << 19 }
        if event.modifierFlags.contains(.shift) { mods |= 1 << 17 }
        if event.modifierFlags.contains(.command) { mods |= 1 << 20 }
        // Bare modifier presses (keyCode of a modifier itself) are ignored.
        let modifierKeys: [UInt16] = [UInt16(kVK_Control), UInt16(kVK_Option), UInt16(kVK_Shift), UInt16(kVK_Command),
                                      UInt16(kVK_RightControl), UInt16(kVK_RightOption), UInt16(kVK_RightShift), UInt16(kVK_RightCommand)]
        if modifierKeys.contains(event.keyCode) || mods == 0 { return }
        let combo = GlobalHotkey.Combination(keyCode: UInt32(event.keyCode), modifiers: mods)
        guard combo.isValid else { return }
        isRecording = false
        window?.makeFirstResponder(window?.contentView)
        onRecorded?(combo)
    }

    func cancelRecording() {
        isRecording = false
        onRecorded?(nil)
    }
}
