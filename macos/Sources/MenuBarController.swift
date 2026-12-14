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

/// The menu bar item (feature 2): a small template clover with a menu for
/// Show/Hide, unseen alerts, server status, Open Alerts, Preferences and
/// Quit. The Dock badge count comes from the same unseen number the
/// notification bridge keeps. The server status is a plain flag the app
/// delegate sets when the bundled server says it is healthy.
final class MenuBarController: NSObject, NSMenuDelegate {
    /// Show or hide the Clover window (AppKit decides the label).
    var onToggleWindow: (() -> Void)?
    /// Open the alerts panel on its Log tab.
    var onOpenAlerts: (() -> Void)?
    /// Open the native Preferences window.
    var onPreferences: (() -> Void)?
    /// Quit the app properly (the delegate stops the server children).
    var onQuit: (() -> Void)?
    /// Is the main window currently visible? For the Show/Hide label.
    var isWindowVisible: (() -> Bool)?
    /// Is the bundled server running? For the status line.
    var isServerRunning: (() -> Bool)?
    /// Latest price text for the focused chart, or nil (an option, off by
    /// default, in `refresh()`).
    var latestPriceText: (() -> String?)?

    private var statusItem: NSStatusItem?
    private var menu: NSMenu!
    private var unseenItem: NSMenuItem!
    private var serverItem: NSMenuItem!
    private var toggleItem: NSMenuItem!
    private var priceItem: NSMenuItem!

    /// Unseen triggered alerts, as the bridge/Preferences last reported.
    private(set) var unseenCount = 0
    /// The bundled server is healthy (set by the app delegate).
    var serverRunning = false {
        didSet { refresh() }
    }

    /// Create the item if the preference allows it. Safe to call again
    /// after the preference changes.
    func install() {
        guard SettingsStore.menuBarItemVisible else {
            remove()
            return
        }
        if statusItem != nil {
            refresh()
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // A plain black template image: AppKit tints it for a light or dark
        // menu bar. The PNG is drawn by macos/assets/make-menu-icon.swift
        // and copied into Resources by build.sh.
        if let url = Bundle.main.url(forResource: "menu-icon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.title = "☘"
        }
        item.button?.toolTip = "Clover Terminal"
        buildMenu()
        item.menu = menu
        statusItem = item
        refresh()
    }

    func remove() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
        }
        statusItem = nil
    }

    var isInstalled: Bool { statusItem != nil }

    /// Update the unseen count (badge number + menu line + title text).
    func setUnseen(_ n: Int) {
        unseenCount = max(0, n)
        refresh()
    }

    /// Rebuild the small dynamic lines. Called when the count or the server
    /// flag changes and when the menu is about to open.
    func refresh() {
        guard let item = statusItem else { return }
        // Title: the unseen count next to the clover, if any.
        let showPrice = SettingsStore.bool(SettingsStore.Key.showMenuBarPrice)
        let price = showPrice ? (latestPriceText?() ?? "") : ""
        var title = price
        if unseenCount > 0 {
            title += title.isEmpty ? "(\(unseenCount))" : " · \(unseenCount)"
        }
        item.button?.title = title
        serverItem?.title = serverRunning ? "Server: Running" : "Server: Stopped"
        if unseenCount > 0 {
            unseenItem.title = "Unseen alerts: \(unseenCount)"
        } else {
            unseenItem.title = "No unseen alerts"
        }
        toggleItem?.title = (isWindowVisible?() ?? true) ? "Hide Clover Terminal" : "Show Clover Terminal"
        priceItem.isHidden = !showPrice
        priceItem.title = "Focused chart: \(price.isEmpty ? "—" : price)"
    }

    private func buildMenu() {
        menu = NSMenu()
        menu.delegate = self
        toggleItem = menu.addItem(withTitle: "Show Clover Terminal", action: #selector(toggleWindow(_:)), keyEquivalent: "")
        toggleItem.target = self
        unseenItem = menu.addItem(withTitle: "No unseen alerts", action: nil, keyEquivalent: "")
        unseenItem.isEnabled = false
        serverItem = menu.addItem(withTitle: "Server: Stopped", action: nil, keyEquivalent: "")
        serverItem.isEnabled = false
        priceItem = menu.addItem(withTitle: "Focused chart: —", action: nil, keyEquivalent: "")
        priceItem.isEnabled = false
        menu.addItem(.separator())
        let open = menu.addItem(withTitle: "Open Alerts", action: #selector(openAlerts(_:)), keyEquivalent: "")
        open.target = self
        let prefs = menu.addItem(withTitle: "Preferences…", action: #selector(openPreferences(_:)), keyEquivalent: ",")
        prefs.keyEquivalentModifierMask = [.command]
        prefs.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit Clover Terminal", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = [.command]
        quit.target = self
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    @objc private func toggleWindow(_ sender: Any?) { onToggleWindow?() }
    @objc private func openAlerts(_ sender: Any?) { onOpenAlerts?() }
    @objc private func openPreferences(_ sender: Any?) { onPreferences?() }
    @objc private func quitApp(_ sender: Any?) { onQuit?() }
}
