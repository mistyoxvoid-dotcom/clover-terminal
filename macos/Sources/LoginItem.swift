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

import Cocoa
import ServiceManagement

/// Launch at login (feature 6). One checkbox in Preferences registers or
/// unregisters the app itself as a login item with SMAppService.mainApp.
/// Nothing is stored anywhere else: the system keeps the registration,
/// and `isEnabled` reads it back from there.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Register (on) or unregister (off). Returns false if the system
    /// refused; the checkbox then falls back to the real state.
    @discardableResult
    static func setEnabled(_ on: Bool) -> Bool {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            return false
        }
        return true
    }

    /// True when this launch came from the login items list, not from a
    /// user double-clicking the app. loginwindow sets the
    /// `keyAELaunchedAsLogInItem` flag in the launch Apple event.
    static var wasLaunchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.bool(forKey: AEKeyword(keyAELaunchedAsLogInItem))
    }
}

private extension NSAppleEventDescriptor {
    func bool(forKey keyword: AEKeyword) -> Bool {
        paramDescriptor(forKeyword: keyword)?.booleanValue ?? false
    }
}
