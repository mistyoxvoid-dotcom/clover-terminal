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
import Sparkle

/// Sparkle auto-update (feature 4). The feed URL lives in Info.plist
/// (`SUFeedURL`, a clearly marked placeholder until the public repo exists)
/// and the EdDSA public key in `SUPublicEDKey`; the private key is in the
/// login Keychain only (see docs/RELEASING.md).
///
/// Automatic checks: ask on first launch. SUEnableAutomaticChecks is false
/// in the plist, so Sparkle does not check on its own until the user opts
/// in through Preferences. The Check for Updates… menu item always works.
final class Updater: NSObject, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?
    /// MODIFIED by Clover Terminal: called before Sparkle installs an update, to save a backup first.
    var beforeInstall: (() -> Void)?

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        beforeInstall?()
    }

    /// The persisted on/off state. Default: off (ask on first launch via
    /// the menu item; Sparkle's own prompt is not forced).
    static var automaticChecksEnabled: Bool {
        get {
            if SettingsStore.has(SettingsStore.Key.autoUpdateOptIn) {
                return SettingsStore.bool(SettingsStore.Key.autoUpdateOptIn)
            }
            return false
        }
        set {
            SettingsStore.set(newValue, SettingsStore.Key.autoUpdateOptIn)
        }
    }

    /// Start the updater. Call once, on the main queue, at launch.
    func start() {
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: nil)
        self.controller = controller
        controller.updater.automaticallyChecksForUpdates = Self.automaticChecksEnabled
    }

    /// Check now, from the menu item (main queue).
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Apply the Preferences toggle right away.
    func applyAutomaticSetting() {
        controller?.updater.automaticallyChecksForUpdates = Self.automaticChecksEnabled
    }
}
