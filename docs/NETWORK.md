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

## Keychain secrets (feature 3)

No new outbound connection. User-entered server secrets (Telegram and
Discord bot keys, admin key, local password, history key) are read from
the login Keychain and passed to the bundled server as environment
variables at launch. They go to no new destination: the server uses a
Telegram or Discord secret only when one is set, and then only to that
service. The local password is the one exception to "this Mac only":
with it set, the server also answers other devices on your network (see
`README.md`, "Local mode"). The app leaves it empty unless you set it in
Preferences → Server Secrets.

## Auto-update (feature 4)

Sparkle fetches the appcast at `SUFeedURL` in `macos/Info.plist` — today
a clearly marked placeholder (`https://example.invalid/clover-terminal/appcast.xml`),
so no connection is made until the public repo URL replaces it. With
automatic checks on (Preferences → Auto-Update), the app fetches that feed
periodically over https and, when a newer signed build exists, downloads
the update zip from the URL in the feed. See `docs/RELEASING.md`.

## Wake and network changes (feature 7)

No new outbound connection. The app watches the network path and Mac wake
locally only; on those moments it asks the page to prove its live
connections. No reload happens and no page state is cleared.

## Chart screenshot (feature 8)

No new outbound connection. The picture is taken inside the app from the
web view and saved or copied locally; nothing is sent anywhere.

## Journal analytics (feature 9)

No new outbound connection. The Analytics tab reads only the trades the
journal has already loaded for this account, and computes in the page.

## Community scripts (`/api/community`)

Local server only. `GET /api/community` and `GET /api/community/{id}` are
served by the bundled server on 127.0.0.1 from the local Postgres database
(`frost_script` and `account_username` tables, `bins/server/src/scripts.rs`).
The handlers make no outbound call. They do not contact any Tradoor-hosted
service or any outside server. Public scripts listed there are only those
this install's own database marks public.

## Funding / OI heat mode (audit feature A)

No new outbound connection and no new endpoint. The heatmap's Source
choice (Funding or Open interest) reads the bundled server's existing
`GET /api/funding` and `GET /api/open-interest` on 127.0.0.1 — the same
recorded series the OI study and Frost's served series already use —
and folds them to the chart's bars in the page. It refetches each
minute so the newest bar stays current. Nothing else is contacted.

## Script and drawing library (audit feature B)

No new outbound connection and no new endpoint. Export writes a local file (name, source/about/tags for a script; market, timeframe, kind, points, style and label for a drawing) built from an explicit field list and deny-list checked before it is written. Import reads a local file only: a script goes to the editor unsaved, a drawing is added new through the existing `POST /api/drawings`. Lists read the existing `GET /api/scripts` and `GET /api/drawings` on 127.0.0.1. Tags stay in the browser's localStorage (`clover:libraryTags`) and in exported files; nothing is sent anywhere new.
