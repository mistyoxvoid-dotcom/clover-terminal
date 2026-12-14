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
/// Feature 1 owns the Notifications section; later features add theirs.
/// Settings live in UserDefaults; no secret is ever kept here.
final class PreferencesWindow: NSObject {
    private var window: NSWindow?
    /// Run on the main queue when a button asks for a test notice.
    var sendTestNotification: (() -> Void)?

    func show() {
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

        heading("More settings soon")
        body("Menu bar, Keychain secrets, auto-update and the global hotkey get their own sections here as they land.")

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

    @objc private func askNow(_ sender: Any?) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
        }
    }
}
