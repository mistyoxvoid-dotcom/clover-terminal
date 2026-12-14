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

import Foundation

/// One place for the app's own settings and for the names of things stored
/// again and again: which alert log lines were already told about, and how
/// many triggered alerts the user has not seen yet. Settings live in
/// UserDefaults; nothing here ever holds a secret.
enum SettingsStore {
    enum Key {
        /// Ask for the notification permission once, at a sensible time.
        static let askedNotifications = "clover.askedNotifications"
        /// Do not tell about the same alert log line twice, not even after
        /// the app starts again.
        static let lastNotifiedLogId = "clover.lastNotifiedLogId"
        /// The newest log line the bridge has told us about now.
        static let lastBridgedLogId = "clover.lastBridgedLogId"
        /// Unseen triggered alerts, for the Dock badge (feature 2).
        static let unseenAlerts = "clover.unseenAlerts"
        /// The newest log line counted as unseen.
        static let lastCountedLogId = "clover.lastCountedLogId"
        /// Show the menu bar item. Default on; the user can hide it.
        static let showMenuBarItem = "clover.showMenuBarItem"
        /// Keep running (server + menu bar) when the window is closed.
        /// Default off: closing the window quits, as before.
        static let keepRunningInMenuBar = "clover.keepRunningInMenuBar"
        /// Show latest focused-chart price in the menu bar (off by default).
        static let showMenuBarPrice = "clover.showMenuBarPrice"
        /// Sparkle automatic update checks (feature 4). Unset = off:
        /// ask on first launch is the default, the user opts in here.
        static let autoUpdateOptIn = "clover.autoUpdateOptIn"
        /// Global hotkey (feature 5). Unset = the default Control+Option+C
        /// is on. Set false disables it. Key code/modifiers are Carbon values.
        static let hotkeyEnabled = "clover.hotkeyEnabled"
        static let hotkeyKeyCode = "clover.hotkeyKeyCode"
        static let hotkeyModifiers = "clover.hotkeyModifiers"
        /// Launch at login (feature 6). The registration itself lives in
        /// the system (SMAppService.mainApp); this key only mirrors what
        /// the user last asked for, so Preferences can show it at once.
        /// Unset = off.
        static let launchAtLogin = "clover.launchAtLogin"
    }

    static var defaults: UserDefaults { .standard }

    static func bool(_ key: String) -> Bool { defaults.bool(forKey: key) }
    static func set(_ value: Bool, _ key: String) { defaults.set(value, forKey: key) }
    static func int(_ key: String) -> Int { defaults.integer(forKey: key) }
    static func set(_ value: Int, _ key: String) { defaults.set(value, forKey: key) }
    static func string(_ key: String) -> String? { defaults.string(forKey: key) }
    static func set(_ value: String, _ key: String) { defaults.set(value, forKey: key) }

    /// Whether a key was ever set (for a toggle that defaults on).
    static func has(_ key: String) -> Bool { defaults.object(forKey: key) != nil }

    /// Menu bar item visibility: on unless the user turned it off.
    static var menuBarItemVisible: Bool {
        has(Key.showMenuBarItem) ? bool(Key.showMenuBarItem) : true
    }
}
