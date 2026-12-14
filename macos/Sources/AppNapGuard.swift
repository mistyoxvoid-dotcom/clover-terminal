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

/// Keep the app's timers running while it runs (feature 7).
///
/// macOS throttles timers and the web view's work in windows it thinks are
/// hidden, covered, or in the background (App Nap). A trading terminal
/// must not be slowed for being hidden in the menu bar, so the app holds
/// a user-initiated activity for its whole life: the system then does not
/// nap it. The activity is released only when the app ends; AppKit does
/// that for us, but `releaseAll` makes it explicit on a real quit.
final class AppNapGuard {
    private var activity: NSObjectProtocol?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiated,
            reason: "Clover Terminal keeps live market data fresh while hidden in the menu bar")
    }

    func releaseAll() {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        started = false
    }

    /// True while the activity is held (for tests and diagnostics).
    var isHolding: Bool { activity != nil }
}
