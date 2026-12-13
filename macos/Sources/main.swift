import Cocoa

// tradoor, as a native macOS app: one AppKit window holding a WKWebView that
// shows the unmodified web app, served by the unmodified tradoor-server, which
// this app starts together with its own PostgreSQL.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
