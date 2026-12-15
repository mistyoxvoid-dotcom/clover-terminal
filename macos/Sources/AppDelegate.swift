import Cocoa
import Network
import UniformTypeIdentifiers
import WebKit
import Carbon

/* MODIFIED by Clover Terminal: app menu, Preferences, notification bridge, menu bar/dock badge. */

/// One native window. Inside it, the Clover Terminal app: a SolidJS page drawn by
/// a Rust/WebAssembly chart engine, given by the server this app starts on
/// 127.0.0.1, with its own PostgreSQL.
///
/// MODIFIED by Clover Terminal: name, bundle, menus, About and Credits.
/// Quit handling (feature 5): the deferred automatic ask a few seconds
/// after a hotkey hide is cancelled here. `quitRequested` is set by
/// quitApp for our own Cmd+Q / menu bar Quit items, and by
/// applicationShouldTerminate itself for every later ask, so a real
/// external quit (Dock Quit, Finder Quit, logout/shutdown) always ends
/// the app. Automatic termination stays off while hidden (Info.plist
/// NSSupportsAutomaticTermination + disableAutomaticTermination in
/// noteHidden), so no automatic ask follows a hide on its own.
final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var loading: NSView!
    private var statusLabel: NSTextField!
    private var spinner: NSProgressIndicator!
    private var supervisor: Supervisor?
    private var started = false
    private var aboutWindow: NSWindow?
    private let notifier = AlertNotifier()
    private let preferences = PreferencesWindow()
    private let menuBar = MenuBarController()
    /// Sparkle auto-update (feature 4).
    private let updater = Updater()
    /// System-wide show/hide hotkey (feature 5).
    private let hotkey = GlobalHotkey()
    /// Held for the app's whole life so App Nap does not slow it (feature 7).
    private let napGuard = AppNapGuard()
    private var unseenCount = 0
    /// The bundled server answered its health check (for the menu bar).
    private var serverHealthy = false
    /// The page reported the focused chart's latest price (feature 2 option).
    private var focusedPriceText = ""
    /// True while the window is hidden by the hotkey or the menu bar item.
    private var hiddenByHotkey = false
    /// True after a real quit has been asked for, until the app ends.
    /// Set by quitApp() for our own quit items and by
    /// applicationShouldTerminate(:) itself for every later ask. The
    /// deferred automatic ask a few seconds after a hotkey hide is the
    /// first ask while hidden with this false; it is cancelled once (see
    /// deferredAskCancelled) and leaves this false, so a later external
    /// quit is still honoured.
    private var quitRequested = false
    /// True when the deferred ask after a hide has already been cancelled
    /// once. A fresh hide clears it, so each hide gets one free cancel.
    private var deferredAskCancelled = false
    /// True while the window is shown (feature 6). Set once at launch:
    /// a login start begins hidden; every other start shows the window.
    private var startedHiddenAtLogin = false
    /// True only during our own orderOut calls. AppKit can ask whether the
    /// app should terminate during that call even though the user asked
    /// for no quit; applicationShouldTerminate uses this to tell that
    /// automatic ask apart from a real Cmd+Q while hidden.
    private var hideInProgress = false
    // MODIFIED by Clover Terminal (feature 3): clover:// URL scheme state.
    private var pendingDeepLink: URL?
    private var pageLoaded = false
    private var deepLinkChecking = false

    /// Mark the window hidden: stop AppKit from automatically ending the
    /// app just because no window is visible. Automatic termination is
    /// declared in Info.plist (NSSupportsAutomaticTermination), so the
    /// counter now has effect and no deferred automatic ask follows the
    /// hide. A real quit (Cmd+Q, menu bar Quit, exit from Dock/Finder,
    /// system logout) still ends it.
    private func noteHidden() {
        if !hiddenByHotkey {
            hiddenByHotkey = true
            deferredAskCancelled = false
            ProcessInfo.processInfo.disableAutomaticTermination(
                "Clover Terminal window is hidden by the global hotkey; the bundled server must stay up")
        }
    }

    /// Mark the window shown again and re-enable automatic termination.
    private func noteShown() {
        if hiddenByHotkey {
            hiddenByHotkey = false
            ProcessInfo.processInfo.enableAutomaticTermination(
                "Clover Terminal window is shown again")
        }
    }
    private var priceTimer: Timer?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let atLogin = LoginItem.wasLaunchedAtLogin
        startedHiddenAtLogin = atLogin
        buildWindow(startHidden: atLogin)
        unseenCount = SettingsStore.int(SettingsStore.Key.unseenAlerts)
        wireNotifier()
        wireMenuBar()
        menuBar.install()
        updateDockBadge()
        updater.beforeInstall = { [weak self] in self?.snapshotLocal("before update") }
        updater.start()
        wireHotkey()
        napGuard.start()
        wireWakeObservers()
        start()
        if atLogin {
            // Feature 6: a login start must not pop a window in the user's
            // face. The window was built hidden (buildWindow startHidden);
            // activating the app here would show it again, so do not.
            // The menu bar item / hotkey brings it back on demand. Without
            // the menu bar item the app still runs its hidden window.
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // A clover:// URL may have started the app before the window existed
        // (see application(_:open:)). The window is built now; if such a link
        // is waiting, make sure a hidden-at-login start shows it. The link
        // itself is delivered by didFinish navigation once the page loads.
        if pendingDeepLink != nil, startedHiddenAtLogin {
            startedHiddenAtLogin = false
            noteShown()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Alerts reach macOS here (macos/Sources/AlertNotifier.swift).
    private func wireNotifier() {
        notifier.onFired = { [weak self] _ in
            guard let self else { return }
            self.unseenCount = SettingsStore.int(SettingsStore.Key.unseenAlerts)
            self.updateDockBadge()
            self.menuBar.setUnseen(self.unseenCount)
        }
        notifier.onOpenAlerts = { [weak self] in
            self?.bringForwardAndOpenAlerts()
        }
        notifier.onBadge = { [weak self] n in
            guard let self else { return }
            self.unseenCount = n
            self.updateDockBadge()
            self.menuBar.setUnseen(n)
        }
        preferences.sendTestNotification = { [weak self] in
            self?.notifier.sendTest()
        }
        preferences.onFeature2SettingsChanged = { [weak self] in
            guard let self else { return }
            self.applyMenuBarSettings()
        }
        // Wire the launch-at-login preference to re-read the real state.
        preferences.onLaunchAtLoginChanged = {}

        // MODIFIED by Clover Terminal (feature 3): a changed secret applies
        // from the next launch of the bundled server. Nothing restarts now.
        preferences.onSecretsChanged = {}
        // MODIFIED by Clover Terminal (feature 4): Checking for Updates…
        // goes through Sparkle; the automatic-checks toggle applies now.
        preferences.onAutoUpdateChanged = { [weak self] in
            self?.updater.applyAutomaticSetting()
        }
        preferences.onCheckForUpdates = { [weak self] in
            self?.updater.checkForUpdates()
        }
        // MODIFIED by Clover Terminal (feature 5): re-register at once.
        preferences.onHotkeyChanged = { [weak self] in
            self?.hotkey.reregister()
        }
        preferences.hotkeyStatusText = { [weak self] in
            guard let self else { return "" }
            if let combo = GlobalHotkey.stored, !self.hotkey.isRegistered {
                return "Could not register \(combo.display). It may already be used by another app or a system shortcut — record a different one."
            }
            return ""
        }
    }

    /// Menu bar wiring (feature 2). The callbacks hop to the main queue
    /// where the controllers expect them.
    private func wireMenuBar() {
        menuBar.onToggleWindow = { [weak self] in
            guard let self else { return }
            if self.window.isVisible {
                // Same rule as the hotkey: hiding must not quit the app
                // when keep-running is off, or Show has nothing to show.
                self.noteHidden()
                self.hideInProgress = true
                self.window.orderOut(nil)
                self.hideInProgress = false
            } else {
                self.noteShown()
                self.window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            self.menuBar.refresh()
        }
        menuBar.onOpenAlerts = { [weak self] in
            self?.bringForwardAndOpenAlerts()
        }
        menuBar.onPreferences = { [weak self] in
            self?.showPreferences(nil)
        }
        menuBar.onQuit = { [weak self] in
            self?.quitApp(nil)
        }
        menuBar.isWindowVisible = { [weak self] in self?.window.isVisible ?? true }
        menuBar.isServerRunning = { [weak self] in self?.serverHealthy ?? false }
        menuBar.latestPriceText = { [weak self] in
            guard let self, !self.focusedPriceText.isEmpty else { return nil }
            return self.focusedPriceText
        }
        menuBar.serverRunning = serverHealthy
    }

    /// Apply the menu-bar preferences right away (show/hide, price, keep-running).
    private func applyMenuBarSettings() {
        if SettingsStore.menuBarItemVisible {
            menuBar.install()
        } else {
            menuBar.remove()
        }
        menuBar.refresh()
    }

    /// Real quit for real: stop the server children, then terminate.
    /// Works while hidden too (feature 5 fix).
    @objc private func quitApp(_ sender: Any?) {
        quitRequested = true
        hideInProgress = false
        napGuard.releaseAll()
        stopSupervisorForQuit()
        NSApp.terminate(nil)
    }

    /// Stop the bundled server once, for a real quit. supervisor.stop()
    /// is not idempotent (it logs lines and closes handles), so a quit
    /// that asks twice (Quit item, then AppKit's termination ask) stops
    /// it only on the first ask.
    private var supervisorStopped = false
    private func stopSupervisorForQuit() {
        guard !supervisorStopped else { return }
        supervisorStopped = true
        supervisor?.stop()
    }

    // MODIFIED by Clover Terminal (feature 5): the shortcut toggles the
    // window from anywhere (hidden, background, another Space).
    private func wireHotkey() {
        hotkey.onFire = { [weak self] in
            self?.toggleMainWindow()
        }
        hotkey.onRegistrationFailed = { [weak self] combo in
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Could not register that shortcut"
                alert.informativeText = "\(combo.display) may already be used by another app or a system shortcut. Record a different shortcut in Preferences → Global Hotkey."
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
        hotkey.start()
    }

    /// Show if hidden/background, hide if showing. Mirrors the menu bar
    /// Show/Hide item (feature 2).
    private func toggleMainWindow() {
        if window.isVisible, NSApp.isActive {
            // Hide, do not close: with keep-running off, closing the last
            // window would quit the app and the second press would find
            // nothing to show. orderOut keeps the window (and the app,
            // its server and the hotkey) alive in the background.
            hideMainWindowForHotkey()
        } else {
            noteShown()
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        menuBar.refresh()
    }

    /// Hide the window for the hotkey and keep the app from terminating
    /// just because its last visible window went away (feature 5).
    private func hideMainWindowForHotkey() {
        // Flags first: orderOut synchronously asks whether the app should
        // terminate after its last window closed. `hideInProgress` tells
        // that automatic ask apart from a real quit while hidden; the
        // ask is cancelled. noteHidden() also disables automatic
        // termination, so AppKit does not ask again a few seconds later
        // and end the hidden app (with its server) on its own.
        noteHidden()
        hideInProgress = true
        window.orderOut(nil)
        hideInProgress = false
    }

    /// Start asking the page for the focused chart's latest price
    /// menu bar price option has text to show. Cheap: one short query every
    /// 5 seconds, only while the option is on.
    private func startPricePollingIfNeeded() {
        guard priceTimer == nil else { return }
        priceTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard SettingsStore.bool(SettingsStore.Key.showMenuBarPrice) else { return }
            self.webView.evaluateJavaScript(
                "window.__cloverPrice || ''",
                completionHandler: { result, _ in
                    if let text = result as? String {
                        DispatchQueue.main.async {
                            if text != self.focusedPriceText {
                                self.focusedPriceText = text
                                self.menuBar.refresh()
                            }
                        }
                    }
                })
        }
    }

    private func updateDockBadge() {
        let n = unseenCount
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }

    /// Bring the window forward, and ask the web page to switch its alerts
    /// panel to the Log tab (the page reads the window name). Opening the
    /// Log counts as viewing the alerts, so the badge clears (feature 2).
    private func bringForwardAndOpenAlerts() {
        noteShown()
        if !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        unseenCount = 0
        updateDockBadge()
        menuBar.setUnseen(0)
        notifier.markAllSeen()
        webView.evaluateJavaScript("window.name = 'clover-open-alerts-log'; window.dispatchEvent(new Event('clover-open-alerts-log'));", completionHandler: nil)
    }

    /// Closing the window is the app's normal end, unless the user chose
    /// "Keep running in menu bar when the window is closed" (feature 2).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if hiddenByHotkey { return false }
        return !SettingsStore.bool(SettingsStore.Key.keepRunningInMenuBar)
    }

    /// With keep-running on, a closed window still leaves the app alive in
    /// the menu bar; make sure the item is there to come back from.
    func applicationDidBecomeActive(_ notification: Notification) {
        if SettingsStore.menuBarItemVisible, !menuBar.isInstalled {
            menuBar.install()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // The synchronous ask during our own orderOut: cancel it.
        if hideInProgress {
            return .terminateCancel
        }
        // The deferred automatic ask a few seconds after a hotkey hide.
        // With automatic termination declared and disabled while hidden
        // (see noteHidden) this ask should not arrive on its own; it is
        // kept and cancelled once as a safety net, so the hidden app and
        // its server stay up. This leaves `quitRequested` false, so a
        // later external quit is still a real quit and ends the app below.
        if hiddenByHotkey, !quitRequested, !deferredAskCancelled {
            deferredAskCancelled = true
            return .terminateCancel
        }
        // Every other ask is a real quit: our own quitApp() items set
        // quitRequested, and an external quit while hidden reaches here
        // after the deferred ask was already cancelled (or when the
        // window was never hidden by the hotkey). Stop the server once
        // and end the app.
        quitRequested = true
        // MODIFIED by Clover Terminal (feature 1): one snapshot a day when quitting.
        snapshotLocal("quit")
        napGuard.releaseAll()
        stopSupervisorForQuit()
        return .terminateNow
    }

    /// MODIFIED by Clover Terminal (feature 7): after the Mac wakes or the
    /// network changes, ask the page to prove its live connections. No
    /// reload happens here; the page's wake path beats each socket and
    /// replaces the silent ones, keeping all page state.
    // MODIFIED by Clover Terminal (feature 2): the path monitor now tells the
    // page both when the network goes away and when it comes back, so the
    // footer and charts can show a real offline state.
    private let pathMonitor = NWPathMonitor()
    private var pathOnline = true
    private func postConnectivity(_ online: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.webView.evaluateJavaScript(
                "window.dispatchEvent(new CustomEvent('cloverConnectivity', { detail: { online: \(online ? "true" : "false") } }))",
                completionHandler: nil)
        }
    }
    private func wireWakeObservers() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(onWakeOrNetwork),
            name: NSWorkspace.didWakeNotification,
            object: nil)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self else { return }
                let changed = self.pathOnline != online
                self.pathOnline = online
                if changed {
                    self.postConnectivity(online)
                    if online { self.onWakeOrNetwork() }
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "clover.pathmonitor"))
    }

    @objc private func onWakeOrNetwork() {
        DispatchQueue.main.async { [weak self] in
            self?.webView.evaluateJavaScript(
                "window.dispatchEvent(new Event('cloverReconnect'))",
                completionHandler: nil)
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        statusLabel.stringValue = "Starting Clover Terminal…"
        spinner.startAnimation(nil)
        do {
            let supervisor = try Supervisor()
            self.supervisor = supervisor
            supervisor.start(
                status: { [weak self] text in
                    DispatchQueue.main.async { self?.statusLabel.stringValue = text }
                },
                ready: { [weak self] url in
                    guard let self else { return }
                    self.serverHealthy = true
                    self.menuBar.serverRunning = true
                    self.startPricePollingIfNeeded()
                    self.spinner.stopAnimation(nil)
                    var request = URLRequest(url: url)
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    self.webView.load(request)
                },
                failed: { [weak self] error in
                    self?.serverHealthy = false
                    self?.menuBar.serverRunning = false
                    self?.show(error: error)
                }
            )
        } catch {
            show(error: error)
        }
    }

    private func show(error: Error) {
        spinner.stopAnimation(nil)
        statusLabel.stringValue = "Clover Terminal could not start"
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Clover Terminal could not start"
        var text = error.localizedDescription
        if let supervisor {
            text += "\n\nThe log is at:\n\(supervisor.logPath)"
        }
        alert.informativeText = text
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Show Log")
        if alert.runModal() == .alertSecondButtonReturn, let supervisor {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: supervisor.logPath)])
        }
        NSApp.terminate(nil)
    }

    // MARK: - Window

    private func buildWindow(startHidden: Bool = false) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Clover Terminal"
        window.minSize = NSSize(width: 720, height: 480)
        // MODIFIED by Clover Terminal (feature 2): full screen is a primary
        // window behaviour, so it joins the window's own Space correctly.
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.center()
        window.setFrameAutosaveName("clover-main")
        window.backgroundColor = NSColor(red: 0x07 / 255, green: 0x09 / 255, blue: 0x07 / 255, alpha: 1)
        window.isReleasedWhenClosed = false

        let configuration = WKWebViewConfiguration()
        // MODIFIED by Clover Terminal: a throwaway web profile for test runs.
        if ProcessInfo.processInfo.environment["CLOVER_EPHEMERAL_WEB"] == "1" {
            configuration.websiteDataStore = .nonPersistent()
        } else {
            configuration.websiteDataStore = .default()
        }
        configuration.userContentController.add(notifier, name: "cloverAlerts")
        // MODIFIED by Clover Terminal (feature 3): results of clover:// actions.
        configuration.userContentController.add(self, name: "cloverNative")
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        // MODIFIED by Clover Terminal (feature 7): never suspend the web
        // view for being detached/hidden; live prices keep flowing.
        if #available(macOS 14.0, *) {
            configuration.preferences.inactiveSchedulingPolicy = .none
        }

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = NSColor(red: 0x07 / 255, green: 0x09 / 255, blue: 0x07 / 255, alpha: 1)
        if #available(macOS 13.3, *) {
            webView.isInspectable = true
        }
        webView.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        loading = buildLoadingView()
        loading.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(loading)
        NSLayoutConstraint.activate([
            loading.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            loading.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            loading.topAnchor.constraint(equalTo: container.topAnchor),
            loading.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        window.contentView = container
        if startHidden {
            // Feature 6: opened by loginwindow, not by the user. Keep the
            // window off screen; no key window, no front order. The web
            // view still loads; the menu bar item or hotkey shows it later.
        } else {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(webView)
        }
    }

    private func buildLoadingView() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(red: 0x07 / 255, green: 0x09 / 255, blue: 0x07 / 255, alpha: 1).cgColor

        let title = NSTextField(labelWithString: "Clover Terminal")
        title.font = NSFont.systemFont(ofSize: 30, weight: .semibold)
        title.textColor = NSColor(red: 0x5E / 255, green: 0xE6 / 255, blue: 0x8C / 255, alpha: 1)
        title.alignment = .center

        spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)

        statusLabel = NSTextField(labelWithString: "Starting Clover Terminal…")
        statusLabel.font = NSFont.systemFont(ofSize: 13)
        statusLabel.textColor = NSColor(white: 0.62, alpha: 1)
        statusLabel.alignment = .center
        statusLabel.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [title, spinner, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
        ])
        return view
    }

    /// Feature 6: after a login start the window is hidden, so a reopen
    /// (Dock icon click) must show it instead of doing nothing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if startedHiddenAtLogin, !window.isVisible {
            startedHiddenAtLogin = false
            noteShown()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            window.makeFirstResponder(webView)
        }
        return true
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // MODIFIED by Clover Terminal (feature 2): hand the page the current path state.
        postConnectivity(pathOnline)
        // MODIFIED by Clover Terminal (feature 3): a URL that started the app runs now.
        pageLoaded = true
        deliverDeepLinkIfReady()
        guard loading.superview != nil else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            loading.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            self?.loading.removeFromSuperview()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        // A reload asked for by a stale navigation is not worth a dialog.
        if (error as NSError).code == NSURLErrorCancelled { return }
        statusLabel?.stringValue = "The page could not load: \(error.localizedDescription)"
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        statusLabel?.stringValue = "The page could not load: \(error.localizedDescription)"
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // MODIFIED by Clover Terminal: a blob download (Export JSON) is not a
        // navigation. Let it become a download so the save panel can ask
        // where the file goes; the old cancel here wrote nothing at all.
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        if isLocal(url) {
            decisionHandler(.allow)
            return
        }
        if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    // MODIFIED by Clover Terminal: a link that asks for a new tab
    // (target="_blank") opens in the default browser, local pages too. The
    // old code loaded a local page into this web view, which replaced the
    // whole app with it; the app has no Back button, so the workspace was
    // gone until a reload. The local server answers on 127.0.0.1, so the
    // browser can open the page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        // window.open('', '_blank') asks with about:blank first and sets the
        // address itself afterwards. There is nothing to open yet: answer
        // null, and the page falls back to a normal navigation, which the
        // policy above sends to the browser.
        if url.scheme?.lowercased() == "about" { return nil }
        if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    // MARK: - WKUIDelegate: confirm, prompt and alert boxes

    // MODIFIED by Clover Terminal: the page asks before it replaces a layout
    // or deletes a saved one. Without this handler a confirm() box never
    // answers, so the click does nothing at all. The box below is the ask.
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { completionHandler(false); return }
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }

    // MODIFIED by Clover Terminal: the name box for "Save the layout in use".
    // Without this handler a prompt() box never answers either.
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = prompt
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
            field.stringValue = defaultText ?? ""
            alert.accessoryView = field
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                completionHandler(field.stringValue)
            } else {
                completionHandler(nil)
            }
        }
    }

    // MODIFIED by Clover Terminal: a plain alert box from the page.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "OK")
            alert.runModal()
            completionHandler()
        }
    }

    // MARK: - WKUIDelegate: file choice

    // MODIFIED by Clover Terminal: "Import JSON" and the Library import use a
    // file input. Without this handler no file dialog opens and nothing
    // happens. The dialog shows only the types the page accepts; the page
    // still checks the file itself.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.title = "Open"
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            // WKOpenPanelParameters carries no accept list, so the types come
            // from the page's own accept attribute. The page accepts JSON:
            // the layout import and the Library import both take .json.
            // MODIFIED by Clover Terminal (feature 4): also .ics and .csv for local calendar import.
            panel.allowedContentTypes = [.json, .commaSeparatedText, .plainText]
            if panel.runModal() == .OK {
                completionHandler(panel.urls)
            } else {
                completionHandler(nil)
            }
        }
    }

    // MARK: - Downloads

    // MODIFIED by Clover Terminal: Export JSON (layouts, Frost Scripts,
    // drawings) downloads a blob file. Without a download delegate the
    // click writes nothing. A save panel asks where, with the page's file
    // name, and macOS asks before it overwrites a file.
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        DispatchQueue.main.async {
            let panel = NSSavePanel()
            panel.title = "Save"
            panel.nameFieldStringValue = suggestedFilename
            panel.canCreateDirectories = true
            panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            if panel.runModal() == .OK, let url = panel.url {
                completionHandler(url)
            } else {
                completionHandler(nil)
            }
        }
    }

    func downloadDidFinish(_ download: WKDownload) {}

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {}

    private func isLocal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    // MARK: - Commands

    @objc private func reload(_ sender: Any?) {
        webView.reload()
    }

    @objc private func hardReload(_ sender: Any?) {
        webView.reloadFromOrigin()
    }

    @objc private func zoomIn(_ sender: Any?) {
        webView.pageZoom = min(webView.pageZoom + 0.1, 3.0)
    }

    @objc private func zoomOut(_ sender: Any?) {
        webView.pageZoom = max(webView.pageZoom - 0.1, 0.5)
    }

    @objc private func zoomActual(_ sender: Any?) {
        webView.pageZoom = 1.0
    }

    @objc private func showInspector(_ sender: Any?) {
        guard #available(macOS 13.3, *) else { return }
        webView.isInspectable = true
        let selector = NSSelectorFromString("_showInspector")
        if webView.responds(to: selector) {
            webView.perform(selector)
        }
    }

    // MARK: - clover:// URL scheme (feature 3)

    /// Handles clover:// URLs: opens the window, waits for the local server, then asks the page.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "clover" {
            pendingDeepLink = url
            // A URL can start the app: AppKit calls this before
            // applicationDidFinishLaunching has built the window, so the
            // window and web view are not there yet. Keep only the link;
            // didFinishLaunching shows the window, and the page load
            // (didFinish navigation) delivers the link.
            guard let window = window, let webView = webView else { return }
            if startedHiddenAtLogin || !window.isVisible {
                startedHiddenAtLogin = false
                noteShown()
                window.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeFirstResponder(webView)
            deliverDeepLinkIfReady()
        }
    }

    private func deliverDeepLinkIfReady() {
        guard let url = pendingDeepLink, pageLoaded, !deepLinkChecking else { return }
        deepLinkChecking = true
        waitForServer(attempts: 0, url: url)
    }

    /// Waits for /api/health, then dispatches the URL to the page. A clear message on timeout.
    private func waitForServer(attempts: Int, url: URL) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8080/api/health")!)
        request.timeoutInterval = 1.5
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200 && data != nil
            DispatchQueue.main.async {
                guard let self else { return }
                if ok {
                    self.deepLinkChecking = false
                    if self.pendingDeepLink == url { self.pendingDeepLink = nil }
                    self.dispatchDeepLink(url)
                } else if attempts < 40 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.waitForServer(attempts: attempts + 1, url: url)
                    }
                } else {
                    self.deepLinkChecking = false
                    self.pendingDeepLink = nil
                    self.showNativeMessage("The clover server is not ready. Try again in a moment.")
                }
            }
        }.resume()
    }

    private func dispatchDeepLink(_ url: URL) {
        let literal = (try? JSONSerialization.data(withJSONObject: url.absoluteString, options: .fragmentsAllowed)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        webView.evaluateJavaScript(
            "window.dispatchEvent(new CustomEvent('cloverDeeplink', { detail: \(literal) }))",
            completionHandler: nil)
    }

    private func showNativeMessage(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Clover Terminal"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Results of clover:// actions from the page (feature 3).
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "cloverNative", let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        // MODIFIED by Clover Terminal (feature 1): show the Backups folder in Finder.
        if type == "revealBackups" {
            DispatchQueue.main.async {
                // MODIFIED by Clover Terminal: use the same data folder the
                // supervisor uses, so CLOVER_DATA_DIR test runs open the
                // folder with the snapshots, not the real one.
                let folder: URL?
                if let override = ProcessInfo.processInfo.environment["CLOVER_DATA_DIR"], !override.isEmpty {
                    folder = URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent("data/Backups", isDirectory: true)
                } else {
                    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                    folder = support?.appendingPathComponent("tradoor/data/Backups", isDirectory: true)
                }
                if let folder = folder, FileManager.default.fileExists(atPath: folder.path) {
                    NSWorkspace.shared.open(folder)
                } else {
                    self.showNativeMessage("No backups folder yet. Back up first.")
                }
            }
            return
        }
        guard type == "shortcutResult", let text = body["message"] as? String else { return }
        DispatchQueue.main.async { [weak self] in self?.showNativeMessage(text) }
    }

    // MODIFIED by Clover Terminal (feature 1): File menu backup items open Settings on Backups.
    @objc func backUpNow(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('cloverOpenBackups', { detail: 'backup' }))", completionHandler: nil)
    }

    @objc func openRestoreBackup(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('cloverOpenBackups', { detail: 'restore' }))", completionHandler: nil)
    }

    // MARK: - Menu

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Clover Terminal", action: #selector(showAbout(_:)), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Preferences…", action: #selector(showPreferences(_:)), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates(_:)), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Source Code", action: #selector(showSource(_:)), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Licenses", action: #selector(showLicenses(_:)), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Clover Terminal", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Clover Terminal", action: #selector(quitApp(_:)), keyEquivalent: "q").target = self
        appItem.submenu = appMenu

        // MODIFIED by Clover Terminal (feature 8): File menu for chart
        // screenshot export (save / copy). No watermark is added.
        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        let saveChart = fileMenu.addItem(withTitle: "Save Chart Image…", action: #selector(saveChartImage(_:)), keyEquivalent: "")
        saveChart.target = self
        let copyChart = fileMenu.addItem(withTitle: "Copy Chart Image", action: #selector(copyChartImage(_:)), keyEquivalent: "")
        copyChart.target = self
        // MODIFIED by Clover Terminal (feature 1): local backup and restore.
        fileMenu.addItem(.separator())
        let backUp = fileMenu.addItem(withTitle: "Back Up…", action: #selector(backUpNow(_:)), keyEquivalent: "")
        backUp.target = self
        let restoreBackup = fileMenu.addItem(withTitle: "Restore from Backup…", action: #selector(openRestoreBackup(_:)), keyEquivalent: "")
        restoreBackup.target = self
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Reload", action: #selector(reload(_:)), keyEquivalent: "r").target = self
        let hard = viewMenu.addItem(withTitle: "Reload Without Cache", action: #selector(hardReload(_:)), keyEquivalent: "r")
        hard.keyEquivalentModifierMask = [.command, .shift]
        hard.target = self
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(zoomActual(_:)), keyEquivalent: "0").target = self
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn(_:)), keyEquivalent: "+").target = self
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut(_:)), keyEquivalent: "-").target = self
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        let inspector = viewMenu.addItem(withTitle: "Web Inspector", action: #selector(showInspector(_:)), keyEquivalent: "i")
        inspector.keyEquivalentModifierMask = [.command, .option]
        inspector.target = self
        viewItem.submenu = viewMenu

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem()
        main.addItem(helpItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Source Code", action: #selector(showSource(_:)), keyEquivalent: "").target = self
        helpMenu.addItem(withTitle: "Licenses and Notices", action: #selector(showLicenses(_:)), keyEquivalent: "").target = self
        helpMenu.addItem(withTitle: "About and Credits", action: #selector(showAbout(_:)), keyEquivalent: "").target = self
        helpItem.submenu = helpMenu
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = main
    }

    // MARK: - About, source and licenses

    // PLACEHOLDER — replace with the real Clover Terminal repository URL before
    // shipping. It is shown in the About panel and must match macos/SOURCE.txt,
    // Info.plist SUFeedURL and docs/RELEASING.md. macos/release-check.py fails
    // (and CLOVER_RELEASE=1 ./macos/build.sh stops) while this placeholder remains.
    private static let cloverSourceCodeURL = "https://example.invalid/clover-terminal"

    /// Who made what: Tradoor and its author are credited here, and nowhere else
    /// in the window.
    private func credits() -> NSAttributedString {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let text = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: 11)
        let small = NSFont.systemFont(ofSize: 10)

        func add(_ line: String, _ font: NSFont = body, bold: Bool = false) {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.paragraphSpacing = 3
            text.append(NSAttributedString(string: line + "\n", attributes: [
                .font: bold ? NSFont.boldSystemFont(ofSize: font.pointSize) : font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]))
        }

        add("Clover Terminal \(version)", body, bold: true)
        add("A native macOS build of Tradoor Terminal.", small)
        add("")
        add("Original work: Tradoor Terminal", small, bold: true)
        add("Copyright its authors: rsalianto and the Tradoor contributors.", small)
        add("GNU Affero General Public License, version 3.", small)
        add("")
        add("Clover Terminal changes: this app's name, icon,", small)
        add("menus, the About text and licenses, and the removal", small)
        add("of the original author's referral and partner links.", small)
        add("")
        add("This app also contains PostgreSQL 18,", small)
        add("Copyright the PostgreSQL Global Development Group", small)
        add("and contributors, under the PostgreSQL License.", small)
        add("")
        add("Source code: \(Self.cloverSourceCodeURL)", small)
        add("Source code file and license texts: App menu → Source Code,", small)
        add("and App menu → Licenses.", small)
        return text
    }

    private func openResource(_ path: String) {
        guard let resources = Bundle.main.resourceURL else { return }
        let url = resources.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            let alert = NSAlert()
            alert.messageText = "The file is missing from this copy"
            alert.informativeText = path
            alert.runModal()
        }
    }

    @objc private func showSource(_ sender: Any?) {
        openResource("SOURCE.txt")
    }

    @objc private func showLicenses(_ sender: Any?) {
        openResource("licenses")
    }

    @objc private func showAbout(_ sender: Any?) {
        // A standard About panel clips long credits. This window is wider
        // and taller, and the credits scroll if the text is still too long.
        if let existing = aboutWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 540),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        panel.title = "About Clover Terminal"
        panel.isReleasedWhenClosed = false
        panel.center()
        aboutWindow = panel

        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        container.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = container

        var top: NSLayoutYAxisAnchor
        if let icon = NSApp.applicationIconImage {
            let imageView = NSImageView(image: icon)
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.imageScaling = .scaleProportionallyUpOrDown
            container.addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
                imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 96),
                imageView.heightAnchor.constraint(equalToConstant: 96),
            ])
            top = imageView.bottomAnchor
        } else {
            top = container.topAnchor
        }

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        container.addSubview(scroll)

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 540))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 4)
        textView.textStorage?.setAttributedString(credits())
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView

        let closeButton = NSButton(title: "Close", target: self, action: #selector(closeAbout(_:)))
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\r"
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(closeButton)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: top, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),
            closeButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            closeButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            closeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 88),
        ])
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func closeAbout(_ sender: Any?) {
        aboutWindow?.close()
    }

    @objc private func showPreferences(_ sender: Any?) {
        preferences.show()
    }

    // MODIFIED by Clover Terminal (feature 4): Sparkle entry point.
    @objc private func checkForUpdates(_ sender: Any?) {
        // MODIFIED by Clover Terminal (feature 1): save a backup before an app update.
        snapshotLocal("before update")
        updater.checkForUpdates()
    }

    /// MODIFIED by Clover Terminal (feature 1): ask the local server for a snapshot
    /// (quit, once a day; before an app update). Loopback only, with the page's Origin.
    private func snapshotLocal(_ reason: String) {
        guard let base = supervisor?.baseURL else { return }
        var req = URLRequest(url: base.appendingPathComponent("api/backups/local"))
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("http://127.0.0.1:\(base.port ?? 8080)", forHTTPHeaderField: "Origin")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["reason": reason])
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
        if sem.wait(timeout: .now() + 8) == .timedOut {
            NSLog("Clover backup snapshot \(reason) timed out")
        }
    }

    // MARK: - Chart screenshot (feature 8)

    /// Ask the page where the focused chart is and what to name the file,
    /// then take a native snapshot at the backing scale and crop to it.
    /// No title or mark is drawn: the picture is the chart as displayed.
    @objc private func saveChartImage(_ sender: Any?) {
        captureChart(toPasteboard: false)
    }

    @objc private func copyChartImage(_ sender: Any?) {
        captureChart(toPasteboard: true)
    }

    private func captureChart(toPasteboard: Bool) {
        webView.evaluateJavaScript(
            "window.dispatchEvent(new Event('clover-chart-info')); window.__cloverChartInfo || null",
            completionHandler: { [weak self] result, _ in
                guard let self else { return }
                guard let info = result as? [String: Any],
                      let rectDict = info["rect"] as? [String: Any],
                      let x = (rectDict["x"] as? NSNumber)?.doubleValue,
                      let y = (rectDict["y"] as? NSNumber)?.doubleValue,
                      let w = (rectDict["width"] as? NSNumber)?.doubleValue,
                      let h = (rectDict["height"] as? NSNumber)?.doubleValue,
                      w > 0, h > 0
                else {
                    self.presentChartError("No chart to save. Open a chart first, then try again.")
                    return
                }
                let fileName = (info["fileName"] as? String) ?? "clover chart.png"
                let cssRect = NSRect(x: x, y: y, width: w, height: h)
                self.takeChartSnapshot(cssRect: cssRect, fileName: fileName, toPasteboard: toPasteboard)
            })
    }

    private func takeChartSnapshot(cssRect: NSRect, fileName: String, toPasteboard: Bool) {
        let config = WKSnapshotConfiguration()
        config.rect = cssRect
        webView.takeSnapshot(with: config) { [weak self] image, _ in
            guard let self, let image else {
                self?.presentChartError("The chart picture could not be taken.")
                return
            }
            guard let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:])
            else {
                self.presentChartError("The chart picture could not be made.")
                return
            }
            if toPasteboard {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setData(png, forType: .png)
            } else {
                let panel = NSSavePanel()
                panel.title = "Save Chart Image"
                panel.nameFieldStringValue = fileName
                panel.allowedContentTypes = [.png]
                panel.canCreateDirectories = true
                panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
                if panel.runModal() == .OK, let url = panel.url {
                    do {
                        try png.write(to: url)
                    } catch {
                        self.presentChartError("The picture could not be saved: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func presentChartError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Chart image"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

}
