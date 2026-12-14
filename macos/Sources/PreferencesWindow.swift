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
import UserNotifications

/// The native Preferences window (Cmd+,). One section per native feature.
/// Feature 1 owns Notifications; feature 2 adds Menu Bar & Dock. Settings
/// live in UserDefaults; no secret is ever kept here.
final class PreferencesWindow: NSObject {
    private var window: NSWindow?
    /// Run on the main queue when a button asks for a test notice.
    var sendTestNotification: (() -> Void)?
    /// Called when the user changes menu-bar / keep-running settings.
    var onFeature2SettingsChanged: (() -> Void)?
    /// Called after a Keychain secret changes (feature 3): the new values
    /// apply from the next launch of the bundled server.
    var onSecretsChanged: (() -> Void)?
    /// Called when the Sparkle automatic-checks toggle changes (feature 4).
    var onAutoUpdateChanged: (() -> Void)?
    /// Called by the Check for Updates Now button (feature 4).
    var onCheckForUpdates: (() -> Void)?
    /// Called when the global hotkey changes (feature 5): re-register now.
    var onHotkeyChanged: (() -> Void)?
    /// Called when launch at login changes (feature 6).
    var onLaunchAtLoginChanged: (() -> Void)?
    /// Current hotkey state for the recorder label (feature 5).
    var hotkeyStatusText: (() -> String)?
    private var hotkeyRecorder: HotkeyRecorderField?
    private var hotkeyStateLabel: NSTextField?
    private var hotkeyEnabledBox: NSButton?
    /// Status labels per secret row, rebuilt each time the window shows.
    private var secretStatusLabels: [String: NSTextField] = [:]
    /// The one shared entry field for the selected secret row.
    private var secretField: NSTextField?
    private var selectedSecret: String?

    func show() {
        refreshSecretStatuses()
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 360),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        panel.title = "Clover Terminal Preferences"
        panel.isReleasedWhenClosed = false
        panel.center()
        window = panel

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        func heading(_ text: String) {
            let label = NSTextField(labelWithString: text)
            label.font = .boldSystemFont(ofSize: 13)
            stack.addArrangedSubview(label)
        }
        func body(_ text: String) {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            stack.addArrangedSubview(label)
        }

        heading("Notifications")
        body("When a Clover alert fires, macOS shows a real notification with the alert name, market and price. Clicking it brings the app window to the front and opens the alerts log.")
        let statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(statusLabel)
        func refreshStatus() {
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                DispatchQueue.main.async {
                    let text: String
                    switch settings.authorizationStatus {
                    case .authorized, .provisional, .ephemeral:
                        text = "Notifications: allowed."
                    case .denied:
                        text = "Notifications: denied. Turn them on in System Settings → Notifications → Clover Terminal. The sound and the in-app notice still work."
                    case .notDetermined:
                        text = "Notifications: not asked yet. The app asks the first time you make an alert."
                    @unknown default:
                        text = "Notifications: unknown state."
                    }
                    statusLabel.stringValue = text
                }
            }
        }
        refreshStatus()

        let testButton = NSButton(title: "Send test notification", target: self, action: #selector(sendTest(_:)))
        testButton.bezelStyle = .rounded
        stack.addArrangedSubview(testButton)

        let askButton = NSButton(title: "Ask for permission now", target: self, action: #selector(askNow(_:)))
        askButton.bezelStyle = .rounded
        askButton.toolTip = "Asks macOS again. If notifications are denied, macOS will not show the prompt again; turn them on in System Settings instead."
        stack.addArrangedSubview(askButton)

        // MARK: - Feature 2: menu bar and Dock (MODIFIED by Clover Terminal)
        heading("Menu Bar and Dock")
        body("The Dock badge counts unseen triggered alerts and clears when you open the alerts Log. The menu bar item shows a small clover, the unseen count and whether the server is running.")

        let showMenuItem = NSButton(checkboxWithTitle: "Show the menu bar item", target: self, action: #selector(menuBarToggled(_:)))
        showMenuItem.state = SettingsStore.menuBarItemVisible ? .on : .off
        stack.addArrangedSubview(showMenuItem)

        let keepRunning = NSButton(checkboxWithTitle: "Keep running in the menu bar when the window is closed", target: self, action: #selector(keepRunningToggled(_:)))
        keepRunning.state = SettingsStore.bool(SettingsStore.Key.keepRunningInMenuBar) ? .on : .off
        keepRunning.toolTip = "When off (the default), closing the window quits Clover Terminal and stops its server. When on, the window closes but the app keeps running in the menu bar."
        stack.addArrangedSubview(keepRunning)

        let showPrice = NSButton(checkboxWithTitle: "Show the latest focused-chart price in the menu bar", target: self, action: #selector(priceToggled(_:)))
        showPrice.state = SettingsStore.bool(SettingsStore.Key.showMenuBarPrice) ? .on : .off
        stack.addArrangedSubview(showPrice)

        // MARK: - Feature 3: Keychain secrets (MODIFIED by Clover Terminal)
        heading("Server Secrets (Keychain)")
        body("Bot tokens and keys the bundled server uses are kept in your login Keychain, never in a file, the log or the database. The app passes them to the server as environment variables when it starts; a change here applies from the next launch. Only whether each secret is set is shown, never its value. Trading keys entered in the web page stay in that page's own encrypted vault and are not stored here. With ad-hoc signing macOS may ask for Keychain access again after a rebuild; a Developer ID signature fixes that.")
        for envName in KeychainStore.secretEnvNames {
            let title = KeychainStore.titles[envName] ?? envName
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8
            row.alignment = .centerY
            let nameLabel = NSTextField(labelWithString: title)
            nameLabel.font = .systemFont(ofSize: 12)
            nameLabel.setContentHuggingPriority(.required, for: .horizontal)
            let statusLabel = NSTextField(labelWithString: KeychainStore.isSet(envName) ? "Set" : "Not set")
            statusLabel.font = .systemFont(ofSize: 12)
            statusLabel.textColor = .secondaryLabelColor
            let edit = NSButton(title: "Add or replace…", target: self, action: #selector(editSecret(_:)))
            edit.bezelStyle = .rounded
            edit.tag = KeychainStore.secretEnvNames.firstIndex(of: envName) ?? 0
            let remove = NSButton(title: "Delete", target: self, action: #selector(deleteSecret(_:)))
            remove.bezelStyle = .rounded
            remove.tag = edit.tag
            row.addArrangedSubview(nameLabel)
            row.addArrangedSubview(statusLabel)
            row.addArrangedSubview(edit)
            row.addArrangedSubview(remove)
            stack.addArrangedSubview(row)
            secretStatusLabels[envName] = statusLabel
        }

        // MARK: - Feature 4: auto-update (MODIFIED by Clover Terminal)
        heading("Auto-Update")
        body("Check for Updates… is in the app menu. When automatic checks are on, the app asks the update feed (SUFeedURL in Info.plist, a placeholder until the public repo exists) whether a newer signed build is ready, and offers it. Updates are verified with the EdDSA key whose public half is in Info.plist; the private half lives in your login Keychain (see docs/RELEASING.md).")

        let autoUpdate = NSButton(checkboxWithTitle: "Automatically check for updates", target: self, action: #selector(autoUpdateToggled(_:)))
        autoUpdate.state = Updater.automaticChecksEnabled ? .on : .off
        autoUpdate.toolTip = "Off by default: the app asks on first launch (Check for Updates… in the app menu). Turn on to let it check in the background."
        stack.addArrangedSubview(autoUpdate)

        let checkNow = NSButton(title: "Check for Updates Now", target: self, action: #selector(checkNow(_:)))
        checkNow.bezelStyle = .rounded
        stack.addArrangedSubview(checkNow)

        // MARK: - Feature 5: global hotkey (MODIFIED by Clover Terminal)
        heading("Global Hotkey")
        body("One shortcut shows or hides the Clover Terminal window from anywhere, even when the app is hidden, in the background, or on another Space. It uses the system hotkey registration (Carbon): no Accessibility permission is needed. Try it now from another app.")

        let hotkeyState = NSTextField(wrappingLabelWithString: "")
        hotkeyState.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(hotkeyState)
        hotkeyStateLabel = hotkeyState
        refreshHotkeyState()

        let recorder = HotkeyRecorderField(frame: .zero)
        recorder.isEditable = false
        recorder.drawsBackground = false
        recorder.bezelStyle = .roundedBezel
        recorder.stringValue = GlobalHotkey.stored?.display ?? "Disabled"
        recorder.toolTip = "Click, then press the new shortcut. Escape cancels."
        recorder.onRecorded = { [weak self] combo in
            guard let self else { return }
            if let combo {
                GlobalHotkey.save(combo)
                recorder.stringValue = combo.display
            } else {
                recorder.stringValue = GlobalHotkey.stored?.display ?? "Disabled"
            }
            if combo != nil { self.onHotkeyChanged?() }
            self.refreshHotkeyState()
        }
        hotkeyRecorder = recorder
        stack.addArrangedSubview(recorder)
        // Clicking the field starts recording (mouseDown in a subclass would
        // be nicer; a plain field + button pair is simpler and testable).
        let recordButton = NSButton(title: "Record New Shortcut", target: self, action: #selector(beginHotkeyRecording(_:)))
        recordButton.bezelStyle = .rounded
        stack.addArrangedSubview(recordButton)

        let resetButton = NSButton(title: "Reset to Default (Control+Option+C)", target: self, action: #selector(resetHotkey(_:)))
        resetButton.bezelStyle = .rounded
        stack.addArrangedSubview(resetButton)

        let disableHotkey = NSButton(checkboxWithTitle: "Enabled", target: self, action: #selector(hotkeyEnabledToggled(_:)))
        disableHotkey.state = GlobalHotkey.stored != nil ? .on : .off
        disableHotkey.toolTip = "Untick to turn the global hotkey off everywhere."
        stack.addArrangedSubview(disableHotkey)
        hotkeyEnabledBox = disableHotkey

        // MARK: - Feature 6: launch at login (MODIFIED by Clover Terminal)
        heading("Launch at Login")
        body("When this is on, macOS opens Clover Terminal when you log in. It starts hidden, in the menu bar only, if \"Keep running in the menu bar when the window is closed\" is on; otherwise it starts with its window hidden in the background and the area stays quiet. macOS keeps the registration in System Settings → General → Login Items.")

        let launchAtLogin = NSButton(checkboxWithTitle: "Open Clover Terminal when I log in", target: self, action: #selector(launchAtLoginToggled(_:)))
        launchAtLogin.state = LoginItem.isEnabled ? .on : .off
        launchAtLogin.toolTip = "Off by default. Uses the system login items service (SMAppService.mainApp)."
        stack.addArrangedSubview(launchAtLogin)

        heading("More settings soon")
        body("That is every native feature: notifications, menu bar and Dock, Keychain secrets, auto-update, this hotkey and launch at login.")

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
        scroll.documentView = content
        content.widthAnchor.constraint(equalTo: scroll.widthAnchor).isActive = true
        content.heightAnchor.constraint(greaterThanOrEqualTo: scroll.heightAnchor).isActive = true

        panel.contentView = scroll
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func sendTest(_ sender: Any?) {
        sendTestNotification?()
    }

    // MARK: - Feature 2 toggles (MODIFIED by Clover Terminal)

    @objc private func menuBarToggled(_ sender: NSButton) {
        // NSButton checkboxes carry their state in `state`; keep it exact.
        let on = sender.state == .on
        SettingsStore.set(on, SettingsStore.Key.showMenuBarItem)
        onFeature2SettingsChanged?()
    }

    @objc private func keepRunningToggled(_ sender: NSButton) {
        let on = sender.state == .on
        SettingsStore.set(on, SettingsStore.Key.keepRunningInMenuBar)
        onFeature2SettingsChanged?()
    }

    @objc private func priceToggled(_ sender: NSButton) {
        let on = sender.state == .on
        SettingsStore.set(on, SettingsStore.Key.showMenuBarPrice)
        onFeature2SettingsChanged?()
    }

    // MARK: - Feature 3 secret rows (MODIFIED by Clover Terminal)

    @objc private func editSecret(_ sender: NSButton) {
        guard KeychainStore.secretEnvNames.indices.contains(sender.tag) else { return }
        let envName = KeychainStore.secretEnvNames[sender.tag]
        selectedSecret = envName
        let alert = NSAlert()
        alert.messageText = "Add or replace secret"
        alert.informativeText = "\(KeychainStore.titles[envName] ?? envName). The value is stored in your login Keychain and passed to the server at launch. It is never shown again."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "Paste the secret here"
        secretField = field
        alert.accessoryView = field
        alert.addButton(withTitle: "Save to Keychain")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            let ok = KeychainStore.set(envName, value: field.stringValue)
            field.stringValue = ""
            if ok {
                refreshSecretStatuses()
                onSecretsChanged?()
            } else {
                let fail = NSAlert()
                fail.messageText = "Could not save to the Keychain"
                fail.informativeText = "Keychain access was refused or failed. Nothing was stored."
                fail.addButton(withTitle: "OK")
                fail.runModal()
            }
        }
        secretField = nil
    }

    @objc private func deleteSecret(_ sender: NSButton) {
        guard KeychainStore.secretEnvNames.indices.contains(sender.tag) else { return }
        let envName = KeychainStore.secretEnvNames[sender.tag]
        if KeychainStore.delete(envName) {
            refreshSecretStatuses()
            onSecretsChanged?()
        }
    }

    private func refreshSecretStatuses() {
        for (envName, label) in secretStatusLabels {
            label.stringValue = KeychainStore.isSet(envName) ? "Set" : "Not set"
        }
    }

    @objc private func autoUpdateToggled(_ sender: NSButton) {
        Updater.automaticChecksEnabled = sender.state == .on
        onAutoUpdateChanged?()
    }

    @objc private func checkNow(_ sender: Any?) {
        onCheckForUpdates?()
    }

    // MARK: - Feature 5 hotkey controls (MODIFIED by Clover Terminal)

    private func refreshHotkeyState() {
        let text = hotkeyStatusText?() ?? ""
        hotkeyStateLabel?.stringValue = text.isEmpty
            ? (GlobalHotkey.stored.map { "Current shortcut: \($0.display)" } ?? "Current shortcut: disabled")
            : text
        hotkeyEnabledBox?.state = GlobalHotkey.stored != nil ? .on : .off
    }

    @objc private func beginHotkeyRecording(_ sender: Any?) {
        hotkeyRecorder?.beginRecording()
    }

    @objc private func resetHotkey(_ sender: Any?) {
        GlobalHotkey.save(.default)
        hotkeyRecorder?.stringValue = GlobalHotkey.Combination.default.display
        onHotkeyChanged?()
        refreshHotkeyState()
    }

    @objc private func hotkeyEnabledToggled(_ sender: NSButton) {
        if sender.state == .on {
            if GlobalHotkey.stored == nil, !SettingsStore.has(SettingsStore.Key.hotkeyKeyCode) {
                GlobalHotkey.save(.default)
            } else {
                SettingsStore.set(true, SettingsStore.Key.hotkeyEnabled)
            }
        } else {
            GlobalHotkey.save(nil)
        }
        hotkeyRecorder?.stringValue = GlobalHotkey.stored?.display ?? "Disabled"
        onHotkeyChanged?()
        refreshHotkeyState()
    }

    @objc private func launchAtLoginToggled(_ sender: NSButton) {
        let on = sender.state == .on
        if LoginItem.setEnabled(on) {
            SettingsStore.set(on, SettingsStore.Key.launchAtLogin)
            onLaunchAtLoginChanged?()
        }
        // Always show the real system state, not the requested one.
        sender.state = LoginItem.isEnabled ? .on : .off
    }

    @objc private func askNow(_ sender: Any?) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
        }
    }
}
