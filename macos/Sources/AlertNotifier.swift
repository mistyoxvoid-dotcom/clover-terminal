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
import UserNotifications
import WebKit

/// Real macOS notifications for Clover alerts.
///
/// Alerts fire in the web page: price alerts when the price crosses a level,
/// rule and Frost Script alerts when a bar closes. The page already plays
/// the user's chosen sound and shows its own toast; what it cannot do in a
/// WKWebView is a browser notice. So the page posts a small message here
/// from `announce()`, and again for each new alert log line the server
/// wrote (alerts the server fired while no page was watching). This file
/// turns those messages into notifications and into the unseen count that
/// feature 2 shows in the Dock.
///
/// Unseen count (feature 2): the shell counts firings itself with a log-id
/// watermark (`clover.lastCountedLogId`), instead of trusting the page's
/// `seen` timestamp. The page marks the log seen by time, and a firing whose
/// server time is not newer than that mark would vanish from the count.
/// The shell adds one for each new firing it is told about and clears the
/// count when the page says the Log was opened and read (`markRead`), or
/// when the app comes to the front and alerts are viewed. Stored ids make
/// a restart show no duplicates and no phantom badge.
///
/// De-duplication: the page's `announce()` and the log line it then writes
/// are the same firing, so the log id is the key. A firing the page
/// announced carries its log id in the follow-up message; a log line that
/// arrives with no announcement is a server firing and gets its own notice.
/// `clover.lastNotifiedLogId` survives a restart, so nothing is told twice.
final class AlertNotifier: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    /// One alert firing as the page reports it.
    struct Fired {
        var alertId: Int = 0
        var logId: Int = 0
        var title: String
        var body: String
        var market: String = ""
        var sound: String = ""
    }

    /// Called on the main queue for every new firing (feature 2's badge).
    var onFired: ((Fired) -> Void)?
    /// Called on the main queue when the unseen count changed (badge).
    var onBadge: ((Int) -> Void)?
    /// Called on the main queue when a window must come to the front and
    /// open the alerts log (a notification click this session made).
    var onOpenAlerts: (() -> Void)?

    private let queue = DispatchQueue(label: "com.cloverterminal.notifier")

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    // MARK: - Permission

    /// Ask once, at a sensible time: the first alert the user makes. When
    /// the answer is denied the app says so in Preferences and goes on
    /// without notices; the in-page toast and sound still work.
    func requestPermissionIfNeeded() {
        guard !SettingsStore.bool(SettingsStore.Key.askedNotifications) else { return }
        SettingsStore.set(true, SettingsStore.Key.askedNotifications)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Apple's own name for a sound the web app can pick: the ten sounds
    /// the page makes itself, mapped to the closest built-in name. An
    /// empty name means the default.
    static func systemSoundName(_ id: String) -> String {
        switch id {
        case "chime", "coin": return "Glass"
        case "bell": return "Basso"
        case "double", "alarm": return "Submarine"
        case "thud": return "Pop"
        case "rise": return "Hero"
        case "fall": return "Funk"
        case "click": return "Tink"
        case "pop": return "Pop"
        default: return ""
        }
    }

    // MARK: - Messages from the web page

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any] else { return }
        let kind = dict["kind"] as? String ?? ""
        switch kind {
        case "ask":
            // The page asks when the user makes an alert: a click is a
            // sensible time, and the browser's own prompt is useless here.
            requestPermissionIfNeeded()
        case "fired":
            let fired = Fired(
                alertId: int(dict["alertId"]),
                logId: 0,
                title: string(dict["title"]),
                body: string(dict["body"]),
                market: string(dict["market"]),
                sound: string(dict["sound"])
            )
            handle(fired, logId: 0, announced: true)
        case "log":
            // A log line, newest first. Only lines newer than the last one
            // we saw count, and a line the page already announced (its id
            // is in `announcedLogIds` of the same batch) is not told twice.
            let announced = Set((dict["announced"] as? [Int]) ?? (dict["announced"] as? [NSNumber])?.map { $0.intValue } ?? [])
            let lines = dict["lines"] as? [[String: Any]] ?? []
            var newest = SettingsStore.int(SettingsStore.Key.lastBridgedLogId)
            for line in lines {
                let id = int(line["id"])
                guard id > newest else { continue }
                newest = max(newest, id)
                if announced.contains(id) {
                    // The page announced this firing itself. Count it once
                    // here by its log id, so the badge does not depend on
                    // the page's seen-by-time count (see header).
                    if id > SettingsStore.int(SettingsStore.Key.lastCountedLogId) {
                        SettingsStore.set(id, SettingsStore.Key.lastCountedLogId)
                        let n = SettingsStore.int(SettingsStore.Key.unseenAlerts) + 1
                        SettingsStore.set(n, SettingsStore.Key.unseenAlerts)
                        DispatchQueue.main.async { [weak self] in self?.onBadge?(n) }
                    }
                    continue
                }
                let fired = Fired(
                    alertId: int(line["alertId"]),
                    logId: id,
                    title: string(line["title"]),
                    body: string(line["body"]),
                    market: string(line["market"]),
                    sound: string(line["sound"])
                )
                handle(fired, logId: id, announced: false)
            }
            SettingsStore.set(newest, SettingsStore.Key.lastBridgedLogId)
        case "unread":
            // The page's own "not looked at yet" count. Kept for the page's
            // Log badge, but the Dock/menu count is owned by the shell
            // (see the header): a page count of 0 must not erase a firing
            // the shell just counted. Only a higher count raises it.
            let n = int(dict["count"])
            let current = SettingsStore.int(SettingsStore.Key.unseenAlerts)
            if n > current {
                SettingsStore.set(n, SettingsStore.Key.unseenAlerts)
                DispatchQueue.main.async { [weak self] in self?.onBadge?(n) }
            }
        case "markRead":
            // The page opened its Log and read it: clear the shell count
            // (feature 2). The watermark is untouched.
            SettingsStore.set(SettingsStore.int(SettingsStore.Key.lastBridgedLogId), SettingsStore.Key.lastCountedLogId)
            SettingsStore.set(0, SettingsStore.Key.unseenAlerts)
            DispatchQueue.main.async { [weak self] in self?.onBadge?(0) }
        default:
            break
        }
    }

    private func handle(_ fired: Fired, logId: Int, announced: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if logId > 0 {
                let last = SettingsStore.int(SettingsStore.Key.lastNotifiedLogId)
                guard logId > last else { return }
                SettingsStore.set(logId, SettingsStore.Key.lastNotifiedLogId)
                // Count this firing as unseen (feature 2). Announced-by-page
                // firings carry no log id here and were counted by the log
                // batch that followed; fire-and-count stays in lockstep.
                if logId > SettingsStore.int(SettingsStore.Key.lastCountedLogId) {
                    SettingsStore.set(logId, SettingsStore.Key.lastCountedLogId)
                    let n = SettingsStore.int(SettingsStore.Key.unseenAlerts) + 1
                    SettingsStore.set(n, SettingsStore.Key.unseenAlerts)
                    DispatchQueue.main.async { self.onBadge?(n) }
                }
            }
            self.post(fired, announced: announced)
            DispatchQueue.main.async { self.onFired?(fired) }
        }
    }

    /// Clear the unseen count (feature 2): the alerts Log was opened and
    /// read, or the app was brought forward and alerts were viewed. The
    /// watermark stays, so old lines are not counted again.
    func markAllSeen() {
        queue.async {
            SettingsStore.set(0, SettingsStore.Key.unseenAlerts)
        }
        DispatchQueue.main.async { [weak self] in self?.onBadge?(0) }
    }

    // MARK: - Posting

    func post(_ fired: Fired, announced: Bool) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            let identifier: String
            if fired.logId > 0 {
                identifier = "clover-alert-log-\(fired.logId)"
            } else if fired.alertId > 0 {
                identifier = "clover-alert-\(fired.alertId)-\(Int(Date().timeIntervalSince1970))"
            } else {
                identifier = "clover-alert-\(UUID().uuidString)"
            }
            let content = UNMutableNotificationContent()
            content.title = fired.title.isEmpty ? "Clover Terminal alert" : fired.title
            content.body = fired.body
            if !fired.market.isEmpty {
                content.userInfo = ["market": fired.market, "alertLogId": fired.logId]
            }
            let name = AlertNotifier.systemSoundName(fired.sound)
            content.sound = name.isEmpty ? .default : UNNotificationSound(named: UNNotificationSoundName(name))
            if settings.authorizationStatus == .denied {
                // No notice can show; the count still moves, and Preferences
                // says why there are no notices.
                return
            }
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            center.add(request) { _ in }
        }
    }

    /// A test notice from Preferences, so the user can see the path works
    /// without waiting for a market to move.
    func sendTest() {
        post(Fired(alertId: 0, title: "Clover Terminal test notice", body: "Alerts will look like this.", sound: "chime"), announced: false)
    }

    // MARK: - Clicks

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            self?.onOpenAlerts?()
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The app is in front: still show the notice, or the sound alone
        // would be all the user gets when the window is covered.
        completionHandler([.banner, .sound])
    }

    // MARK: - Helpers

    private func int(_ value: Any?) -> Int {
        switch value {
        case let n as Int: return n
        case let n as NSNumber: return n.intValue
        case let n as Double: return Int(n)
        case let s as String: return Int(s) ?? 0
        default: return 0
        }
    }

    private func string(_ value: Any?) -> String {
        (value as? String) ?? ""
    }
}
