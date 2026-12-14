<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Network connections

Clover Terminal runs everything it can on this Mac. The server and its
database listen on 127.0.0.1 only.

## Native notifications (feature 1)

No new outbound connection. A notification is shown by macOS itself through
`UNUserNotificationCenter`; nothing leaves the machine. The web page talks
to the app shell inside the same process (WKScriptMessageHandler).

## Menu bar and Dock badge (feature 2)

No new outbound connection. The badge is a local Dock label.

## Auto-update (feature 4, later)

When Sparkle is added, the app will fetch an appcast from a single feed
URL (configured in `macos/Info.plist`, placeholder until the public repo
URL exists). That connection is described in `docs/RELEASING.md`.
