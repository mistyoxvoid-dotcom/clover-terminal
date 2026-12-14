import Cocoa

// tradoor, as a native macOS app: one AppKit window holding a WKWebView that
// shows the unmodified web app, served by the unmodified tradoor-server, which
// this app starts together with its own PostgreSQL.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
// MODIFIED by Clover Terminal (feature 5): automatic termination is
// declared in Info.plist (NSSupportsAutomaticTermination); enable it here
// too so the hidden window's opt-out counter (noteHidden) takes effect
// and no deferred automatic termination ask follows a hotkey hide.
ProcessInfo.processInfo.automaticTerminationSupportEnabled = true
app.run()
