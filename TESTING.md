<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Testing Clover Terminal

This repository is **Clover Terminal**: a rebranded build of the Tradoor Terminal code base (AGPL-3.0) with a native macOS app, extra features, and many bug fixes. This branch is 95 commits ahead of `tradoor-terminal/tradoor` `main`.

**This is a testing build.** Read [Status and limits](#status-and-limits) before you file a bug.

## Download and install on your Mac

1. Open the [latest release](https://github.com/mistyoxvoid-dotcom/clover-terminal/releases/latest) and download **`Clover-Terminal-0.14.1.dmg`**.
2. Open the disk image and drag **Clover Terminal** into **Applications**.
3. Open Clover Terminal. The app brings its own database and server and needs nothing else installed.
4. **First open on another Mac:** the app is not notarized by Apple yet (no Developer ID on this build), so macOS blocks it once. Do one of these:
   - **macOS 15 or later:** try to open it, then go to **System Settings → Privacy & Security**, press **Open Anyway**, and open Clover Terminal again.
   - **Older macOS:** Control-click (or right-click) Clover Terminal, choose **Open**, then **Open** again.
   - **Terminal:** `xattr -dr com.apple.quarantine "/Applications/Clover Terminal.app"` and then open it.
   The disk image also has a file **Install Clover Terminal.txt** with these steps.

Requirements: macOS 13 or later, Apple silicon or Intel. Your data stays in `~/Library/Application Support/tradoor`. The app checks for updates at this repository's latest release (GitHub); automatic checks are off by default.

The full test record is in [`docs/QA-REPORT.md`](docs/QA-REPORT.md). Feature details are in [`docs/FEATURES.md`](docs/FEATURES.md) and [`HANDOFF.md`](HANDOFF.md). `README.md` is the upstream Tradoor Terminal readme; its build commands still apply here.

## What is new in this branch

Grouped by area. Each line is at least one commit; the full list is `git log --oneline tradoor-terminal/tradoor/main..HEAD` (or `git log --oneline` here).

**Name and brand**
- The app, web pages, server messages, help text and Info.plist say Clover Terminal. `macos/brand-check.py` fails the build if the old name appears in the shipped binaries or pages.

**Native macOS app (`./macos/build.sh`)**
- Universal app (`x86_64` + `arm64`) with the web app, `tradoor-server`, `tradoor-recorder` and PostgreSQL inside `Clover Terminal.app`. The app starts its own database and server on 127.0.0.1 and shows the terminal in a WKWebView window.
- Signed Sparkle 2 appcast and `.zip` written to `dist/updates/`; "Check for Updates…" in the app menu; automatic checks off by default.
- Launch at login; system-wide show/hide hotkey (default `Control+Option+C`, changeable in Settings); Dock badge and menu bar item with unseen alert count, server state and menu; native notifications for triggered alerts; server secrets in the macOS Keychain; App Nap guard and wake/network reconnect; native dialogs for the page's confirm, prompt, file choice and download asks (so exports and file inputs work in the app).
- Chart screenshot export (File → Save Chart Image… / Copy Chart Image).
- `clover://` URL scheme shortcuts, e.g. `clover://price/ETHUSDT` and `clover://alert?symbol=ETHUSDT&price=3000&dir=above`. A link that starts the app from closed works too.

**Five added features**
1. **Local backup and restore** — Settings → Backups and File → Back Up… / Restore from Backup…. Server writes `.cloverbackup` files into `{data}/Backups` (default `~/Library/Application Support/tradoor/Backups`). A backup is taken automatically before several destructive actions (reset workspace, delete all footprints, delete all candle history, delete alerts/log, clear drawings, delete layout, layout import, restore). Retention: last 10 plus one per day for 14 days.
2. **Offline state** — footer shows `No connection • last data HH:MM:SS`, the chart badge reads OFFLINE, and a "Reconnected" toast appears when the network returns.
3. **Shortcuts / `clover://` links** — see above.
4. **US economic calendar** — opt-in online US feed, **off by default** (when on, the server contacts api.nasdaq.com and federalreserve.gov); the panel shows the host names. Local events: add by hand (title, date, optional time UTC, impact), import `.ics` or `.csv`, remove. Chart toolbar buttons **Funding events** and **Calendar** draw vertical markers on the chart (funding at 8h UTC settlements; calendar from local events and, when enabled, the online feed).
5. **Portfolio and tax export** — a read-only Portfolio panel (venue and asset exposure, total USD; shows unsupported or not-connected venues) and a Journal "Tax export" dialog (year, FIFO/LIFO/average cost, paper trades excluded by default, CSV with disclaimer and printable HTML).

**Fixes and other additions**
- **Journal and tax math**: reward:risk now uses the gain/loss the legs make; planned RR includes legs; closes past what was held are trimmed in the journal and in the tax export (same as the server's book); `runTo()` caps each take/cut at what is held at that moment.
- **Journal panel**: re-reads trades on open and while open; the dialog body scrolls so the Add a trade button is reachable; new Analytics tab (win rate, average win/loss, profit factor, expectancy, drawdown, best/worst day).
- **Backups**: backup list gets a backup's time from its file name (no reading whole files); restore SQL fixes (JSON cast, sequence sync, `json_agg` rows); regression tests for every table and a restore round-trip.
- **Alerts**: funding and open-interest alert types (server-checked every 20 s); a refused page-reported trigger no longer suppresses the next real firing's notice.
- **Heatmap**: funding / open-interest heat mode; scale clamped to the 2nd–98th percentile, legend says clamped.
- **Correlation matrix panel**; pasting a symbol list appends on Enter.
- **Script and drawing library** (Commands → Library).
- **Command search** matches both numbers (singular/plural); Settings copy fixes (`{0}` literal, etc.); DNS-over-HTTPS setting.
- **Build**: the web type check runs before the web build; brand check; universal build; optional notarization; release check blocks placeholder URLs.

## Build and run

### A. macOS app (recommended for testers)

Needs: macOS with Xcode command line tools, Rust with the `wasm32-unknown-unknown` target, `wasm-bindgen-cli` 0.2.128, Deno 2. PostgreSQL does not need to be installed; the build scripts put it in the app once and reuse it.

```sh
./macos/build.sh
open "dist/macos/Clover Terminal.app"
```

The build writes `dist/macos/Clover Terminal.app` and `dist/macos/Clover Terminal.dmg`. It runs the brand check and the web type check. Without a Developer ID certificate the app is signed ad-hoc, which runs on the Mac that built it only — macOS blocks a downloaded copy that has not been notarized.

The app keeps its data in `~/Library/Application Support/tradoor` by default.

### B. Browser / Docker (local mode, no Telegram or Discord bot)

```sh
cp .env.example .env     # set POSTGRES_PASSWORD and TRADOOR_LOCAL_PASSWORD (12+ characters)
docker compose -f compose.local.yml up -d --build
```

Open http://127.0.0.1:8080 and enter the local password once per browser. The first build takes a while.

### C. Throwaway data folder (safe testing)

To test without touching your normal data:

```sh
CLOVER_DATA_DIR=/tmp/clover-test CLOVER_EPHEMERAL_WEB=1 open "dist/macos/Clover Terminal.app"
```

- `CLOVER_DATA_DIR` puts the database, data and Backups under that folder.
- `CLOVER_EPHEMERAL_WEB=1` makes the web profile non-persistent (browser storage, IndexedDB and local events start fresh each launch).
- A port collision guard stops PostgreSQL from taking the server port if the preferred ports are busy.

These overrides only move where test data lives. They do not disable any check.

### Tests

```sh
cargo test
cd web && npm run check && npm run test
```

`deno test` with full type-checking currently fails on a pre-existing `owner.ts:124 Cannot find name 'history'`; use `deno test --no-check` for the files you run, or `npm run test` (which runs `deno test --allow-read=src/wasm`). Four test files need `--allow-read` for the wasm binaries (formula-columns, tdc-write, hyperliquid, lighter-signer).

## Test checklist

Use a throwaway folder (C). Exact texts and numbers below were seen in the real app during the QA passes; your prices and times will differ, but the shape should match.

### T1. Backups and restore (feature 1)
1. Settings → Backups → **Back up now**. A new `clover-backup-YYYY-MM-DD-HH-MM-SS-manual.cloverbackup` row appears in the list, newest first, with a local date/time, size and workspace row count.
2. Delete something that has a pre-delete snapshot, e.g. Settings → General → Footprints in this browser → **Delete all** (after browser data exists; see T6). Confirm text says "A backup is saved first." After OK the card reads `nothing · 0 markets`, and a `…-before-delete-footprints` backup is listed.
3. **Restore** on an older snapshot: a new `…-before-restore.cloverbackup` is created first, then the data returns.
4. **Restore from file…**: pick a copied `.cloverbackup` from another folder. Try a damaged file (text renamed to `.cloverbackup`) — the app must refuse it and change nothing. (File picker steps are in `HANDOFF.md`, "Hand tests".)
5. **Show in Finder** opens the Backups folder in Finder.

### T2. US economic calendar (feature 4)
1. Add the panel: the `+` button on a panel group → **US Economic Calendar new tab** (or Commands). The online feed is **off** by default: text reads `Online calendar is off. Add events by hand or import a local .ics or .csv file.` Turning the feed on makes the server call api.nasdaq.com and federalreserve.gov; real US releases then appear (e.g. Core PPI m/m, PPI m/m), and turning it off restores the note.
2. Manual add: type a title, pick a date, press **Add event**. The row appears under its day with the impact (e.g. `QA10 manual event · medium`), and stays after a page reload. Pressing Add with no title shows the toast `Add a title and a date (YYYY-MM-DD)`.
3. `.ics` import: click **Import .ics or .csv**, choose a file. With two good VEVENTs and one missing a date the toast says `Imported 2 events` / `1 row skipped`; the timed event shows its local time and the all-day event shows `–`. With one good row and one bad row it says `Imported 1 event` / `1 row skipped`.
   Example file:
   ```
   BEGIN:VCALENDAR
   BEGIN:VEVENT
   DTSTART:20261217T143000Z
   SUMMARY:QA11 ICS release
   END:VEVENT
   END:VCALENDAR
   ```
4. `.csv` import: header needs `title` (or `event`/`name`) and `date` (or `datetime`/`at`/`time`); optional `time` and `impact` (`high`/`medium`/`low` or 3/1/red/green). Example:
   ```
   title,date,time,impact
   QA11 CSV event,2026-12-19,15:00,high
   QA11 CSV allday,2026-12-20,,low
   ```
   Rows appear under Sat 19 Dec with `· high` and Sun 20 Dec with `· low`.
5. Empty or damaged files (`.ics` with `hello`, CSV without title/date headers) must show `Calendar file not imported` with a reason and add nothing.
6. Chart markers: chart toolbar **Calendar** and **Funding events** toggle vertical markers on the chart. Calendar events show as labelled lines; funding shows at 8h UTC settlements.

### T3. Strategy tester, Optimize, Markets (backtest)
1. Chart toolbar **Strategy tester** (flask). The test runs at once on open and again on each setting change (there is no Run button in the Strategy tab).
2. On BTCUSDT 1h with 1,501 bars the default EMA 1 strategy showed `+7.18% DD -21.13% PF 1.04 61 trades`, Win 32.79%, net $718.07, costs −$532.20, Sharpe 0.96.
3. Tabs: Summary, Trades (row count, Newest first, Download CSV), Charts (Equity, Drawdown), Strategy (templates Follow the trend / Buy the dip / Breakout / Bollinger bounce / MACD with the trend, rule sections), Optimize, Markets.
4. **Optimize**: the button reads `Run 10 tests` for the default EMA length grid. Press it; the grid fills (+9.84% at length 5, +1.58% at 6, −2.60% at 7, +0.19% at 8…), the pick line reads `EMA 1 · length 10 · the best`, and **Use these settings** re-runs the Summary (it changed to +16.04%, DD −16.39%, PF 1.24, 57 trades). `Tune on` above 0% splits tuned/kept-back results.
5. **Markets**: `Test on 7 markets` runs the strategy on the chart and watchlist markets and fills a table (BTCUSDT bybit-perp, binance-spot, binance-perp, ETHUSDT binance-perp, …).

### T4. Journal, tax export, alerts
1. Journal shows trades added while it is open (it refreshes on open and while open).
2. Add a trade with a leg plan; planned R:R shows the gain/loss the legs make, not price distance. Closes past what was held are trimmed (same as the server).
3. Journal **Tax export**: choose year and method (FIFO default), see rows and totals (proceeds, basis, gain), then Download CSV / Print.
4. Journal **Analytics** tab renders the statistics.
5. Alerts: create a price alert from the chart; when it fires you get the in-app toast and, in the macOS app, a native notification; closing and restarting the app sends nothing twice. Funding / Open interest alerts are available in the new-alert form.

### T5. Indicators, watchlist, charts
1. Chart toolbar **Indicators** (count badge). In the picker search or scroll to MACD and click its `+`. A MACD pane appears (`MACD 12 26 9`), the badge count increments, and the workspace saves `studies= macd:12:26:9`.
2. Watchlist **Add a market** adds the market and saves it to the workspace.
3. Chart toolbar **Heatmap**, **Funding events**, **Calendar** toggle without errors.

### T6. Browser footprints and candle history (Settings → General)
1. To get browser-recorded data, put a chart on a market the server does not record, e.g. `binance-perp:SOLUSDT` (the server records 17 BTC/ETH/XAU/HYPE venues only; check `GET /api/footprint/markets`). The browser recorder and candle-history fill write to IndexedDB while the chart is open (give it about 30 s).
2. Settings → General → **Footprints in this browser** → Stored here shows the market, hours and size, with **Delete all**. Clicking it shows the confirm ("Delete every footprint recorded in this browser? … A backup is saved first."). After OK the card reads `nothing · 0 markets`.
3. **Candle history in this browser** → **Delete all** shows its confirm. After OK the card reads `nothing · 0 markets` and a `…-before-delete-candle-history` backup exists.

### T7. Trading accounts (testnet only)
1. Settings → Trading accounts has tabs Accounts / Keys / Guards / Closing and a **TESTNET** badge. It says `No trading account yet. Add one to trade from a Trade panel.`
2. **+ Add account** → Hyperliquid: Testnet note, Name, **Connect a wallet** (in a plain WKWebView with no browser wallet it shows `No browser wallet found: install MetaMask, Phantom or Rabby, or paste a key below`), **Paste a key made on Hyperliquid**, **Watch an address**.
3. Watch an address with a valid `0x…` address adds a read-only row (`watch only`) and Remove → `Remove it?` deletes it.
4. Paste a key: **use testnet keys only.** A random 64-hex throwaway key with a different owner address showed `▲ That key is not a trading key of 0x1111…1111 on Hyperliquid testnet`; a 64-character non-hex key showed `▲ That is not a private key (64 hex characters)`. The keys and accounts live only in the browser's encrypted store; the server never receives them.
5. Keys tab shows the three encryption layers; Guards shows the per-order limits (At most 25000 USD, Price band 5%, Slippage 1% by default); Closing shows the close-parts defaults and "Ask before a position closes".

### T8. Offline, links, macOS shell
- Turn Wi-Fi off: footer shows `No connection • last data HH:MM:SS`, chart badge OFFLINE; back on: `Reconnected` toast and `• 1 online`.
- With the app open: `open "clover://price/ETHUSDT"` and `open "clover://alert?symbol=ETHUSDT&price=3000&dir=above"`. The first opens the chart, the second creates an alert (duplicates refused). A `clover://` link that launches the closed app must not crash it.
- macOS hand tests (see `HANDOFF.md`, "Hand tests"): full screen, small and large window, global hotkey hide/show (default Control+Option+C), Stage Manager, sleep/wake, launch at login, menu bar item, Dock badge, File → Save Chart Image… / Copy Chart Image, native file pickers for restore-from-file and calendar import, and Sparkle "Check for Updates…" (the feed is a placeholder, so it shows a feed error until the real URL is set).

## Status and limits

- **Testing build, not notarized.** The About panel / Source Code menu (`macos/Sources/AppDelegate.swift`), `macos/SOURCE.txt` and the Sparkle feed URL (`macos/Info.plist`) now point at `https://github.com/mistyoxvoid-dotcom/clover-terminal` and its latest release; `python3 macos/release-check.py "dist/macos/Clover Terminal.app"` passes. The build is ad-hoc signed (no Apple Developer ID on this machine), so macOS blocks the first open on another Mac until the reader follows the steps in [Download and install on your Mac](#download-and-install-on-your-mac). With a Developer ID and notarization the same steps would not be needed.
- **Auto-update install:** the Sparkle feed and signed appcast are published with each release, and the app fetches them, but installing an update over an existing app needs the same code-signing certificate on both builds; that was not seen to complete with ad-hoc builds. For now, update by downloading the new `.dmg`.
- **Tested only on a throwaway data folder** for the QA passes; your own data has not been migrated or touched.
- **Not exercised live:** completing a trading-key import with a real registered testnet agent key; placing real orders; online calendar failure state with no network; all Exchange venues; native file pickers and hand tests marked "needs hand test" in `HANDOFF.md`; the Playwright-free automation limits listed in `docs/QA-REPORT.md`.
- **Network:** charts, the browser footprint recorder, candle-history fill and the optional online calendar need outbound access to the exchanges (and nasdaq.com / federalreserve.gov for the online calendar). Offline these show the offline/empty states.

## How to report a test result

Open an issue with: what you did (steps), what you saw (exact text or numbers), what you expected, the app build (version `0.14.1` or commit hash) and whether you used `CLOVER_DATA_DIR` / `CLOVER_EPHEMERAL_WEB=1`. Screenshots help. Do not paste real private keys, API keys or account secrets.
