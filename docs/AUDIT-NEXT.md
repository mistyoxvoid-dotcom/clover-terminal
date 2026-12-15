<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Audit for the next five features (backup, offline, shortcuts, funding/calendar, portfolio/tax)

Date: 15 December 2026. State: audit only. No app code changed by this
document. Read from the code, the running server (`127.0.0.1:8080`,
health `{"db":true,"local":true,"ok":true}`), the live database
(`postgres://tradoor@127.0.0.1:5438/tradoor`), the data folder and shell
fetches from this Mac. Numbers are live on this install unless marked.

## A. Backup: where user data lives

### Browser storage (WKWebView data, `~/Library/WebKit/com.cloverterminal.app`, 82 MB)

IndexedDB (`WebsiteData/IndexedDB`):

| Database | Contents | Class |
| --- | --- | --- |
| `tradoor-trade` | trading accounts + encrypted key vault (AES-256-GCM, per-key key wrapped by a non-extractable browser key and optional passphrase PBKDF2 600,000 rounds); `web/src/trade/keystore.ts` | **NEVER copied** (keys stay in place) |
| `clover-candles` | browser candle cache, 500 MB cap, evicts least recent; `web/src/engine/candle-store.ts` | re-fetchable market data |
| `tradoor-heatmap` | browser-sampled order-book heat hours; `web/src/engine/heat-store.ts` | re-fetchable market data |
| `tradoor-footprint` | footprints recorded in this browser; `web/src/lib/fp-store.ts` | re-fetchable market data (optional) |

localStorage (`WebsiteData/LocalStorage`, all under the `clover:` prefix
except where noted; keys from `web/src/lib/prefs.ts` and the code):

- **User data / settings (include in backup):** `clover:workspace` (the
  layout doc, mirrored to the server `workspace` table), `clover:workspace-owner`,
  `clover:frostScripts` (browser copy of Frost Scripts; server is the source
  of truth), `clover:libraryTags`, `clover:libraryTags`-style per-item tags,
  chart settings (`clover:chartView`, `clover:desktop`, `clover:magnet`,
  `clover:smoothZoom`, `clover:tpoSplit`, `clover:pickerTab`, `clover:railShown`,
  `clover:drawFavs`, `clover:drawFavsOnChart`, `clover:favBarAt`,
  `clover:drawingStyles`, `clover:drawingLastLook`, `clover:sounds`,
  `clover:alert-style`, `clover:alerts-seen`, `clover:journal-tab`,
  `clover:journal-calendar-unit`, `clover:indicatorFavourites`,
  `clover:tradeGuards`, `clover:tradeBinds`, `clover:tradeAccounts` (count),
  `clover:closePrefs`, `clover:domTradeUsd`, `clover:domLiveUsd`,
  `clover:trainingChart`, `clover:trainingDom`, `clover:trainingDomShown`,
  `clover:tradeBaskets`, `clover:tradeLastAccount`, `clover:announcementsSeen`,
  `clover:signals-told`, `clover:messenger-dev-seen`, `clover:username`,
  `clover:days` (day feed), `clover:tradoor.history`, `clover:tradoor.footprint`,
  `clover:strategyLive:*`, `clover:domAccount:*`, `clover:algo*`,
  cleared-drawing keys, saved-alert style).
- **Session / identity (do not copy as data; re-created on sign-in):**
  `clover:owner` (browser id), `clover:session` (16-hex mark; the real token
  is the httpOnly `tradoor_session` cookie in
  `~/Library/HTTPStorages/com.cloverterminal.app.binarycookies`),
  `clover:signedOutNotice`, `clover:discordPending`.
- **Transient:** `clover:unreachable` (reach back-off list),
  `clover:searchExchange`.

### Server database (PostgreSQL in `~/Library/Application Support/tradoor/postgres`, 353 MB)

Schema version: **65** (`refinery_schema_history` max `version` 65, name
`metric_alerts`; 65 files in `migrations/`, V1–V65). Never edit an
existing migration; a new migration is V66 if needed.

**User data (include in backup):**

| Table | Rows now | Size | Notes |
| --- | ---: | ---: | --- |
| `workspace` | 1 | 208 kB | workspace doc + named saved layouts (`/api/workspaces`) |
| `drawing` | 0 | 48 kB | chart drawings, per owner/market/timeframe |
| `alert` | 0 | 64 kB | price/rule/script/metric alerts |
| `alert_log` | 0 | 64 kB | triggered-alert log |
| `journal_trade` | 0 | 88 kB | journal trades (hand + synced from trading account fills) |
| `journal_review` | 0 | small | weekly reviews |
| `frost_script` | 0 | 72 kB | account Frost Scripts |
| `training_account` | 1 | 32 kB | paper-trading wallet/run |
| `training_order` | 0 | 24 kB | paper open orders |
| `training_position` | 0 | 32 kB | paper positions |
| `training_trade` | 0 | 48 kB | closed paper trades |
| `indicator_favourite` | 0 | 16 kB | favourite indicators |
| `flow_watch` / `flow_follow` | 0 / 0 | small | flow panel prefs |
| `signal_watch` | 0 | 16 kB | watched signals |
| `account` | 1 | 88 kB | local owner account |
| `account_username` | 0 | small | chosen username |
| `telegram_link` / `discord_link` | 0 / 0 | small | messenger links |
| `push_device` / `notify_sent` | 0 / 0 | small | push subscriptions / dedupe |
| `account_session` | 35 | small | live sessions (exclude: auth state) |

**Re-fetchable market data (optional, excluded by default; size shown in UI):**

| Table | Rows now | Size |
| --- | ---: | ---: |
| `funding` | 17,042 | 1,760 kB |
| `open_interest` | 624,250 | 108 MB |
| `heatmap_block` | 4,502 | 71 MB |
| `footprint_minute` | 16,124 | 5,216 kB |
| `footprint_hour` | 393 | 664 kB |
| `footprint_archive` | 0 | small |
| `second_bars` | 16,714 | 10 MB |
| `long_short` | 1,368 | 3,272 kB |
| `liquidation` | 16,422 | 3,488 kB |
| `liquidation_minute` | 227 | 288 kB |
| `flow_minute` | 65,597 | 13 MB |
| `flow_event` | 0 | small |
| `index_bar` / `index_hour` / `index_tick` | — | 1,120 kB / 360 kB / — |
| `signal` / `signal_scan` / signal backtests | 9 / 10 | 112 kB etc. |
| `market_cap`, `partition`, `ingest_run`, `data_gap`, `tracked_market` | — | — |

**Files** on disk (`~/Library/Application Support/tradoor/data`, 3.2 MB):
`series/index/IHSG/1d/*.tdc.gz` (37 files), `metrics/funding`,
`metrics/open-interest`, `metrics/liquidations`, `metrics/long-short`
archives — market data, re-fetchable. `tradoor.log` (about 19 MB) is a log,
not user data. `app.ron` (9.9 kB) is configuration. `postgres/` is the
database cluster itself.

**Never in a backup:** Keychain secrets (Telegram/Discord/admin/local
password/history keys, login Keychain), the encrypted trading-key vault
(`tradoor-trade` IndexedDB) and its passphrase, the session cookie/token,
`app.ron` server secrets, logs.

**Schema/migration version for the manifest:** 65 (the app can add 66 if
needed, never edit V1–V65).

## B. Offline: what the page knows about connection state today

- **Chart LIVE badge:** `web/src/panels/ChartPanel.tsx` (`LIVE` map near
  line 217, `LiveBadge` near line 2972) shows `LIVE`, `CONNECTING`,
  `NO TICKS`, `RECONNECTING`, `CLOSED BARS`, plus `RELAY`. The status is
  `LiveStatus = 'off' | SocketState` (`web/src/engine/protocol.ts:7`),
  `SocketState = 'connecting' | 'live' | 'stalled' | 'retrying'`
  (`web/src/engine/streams.ts:14`). Streams set `stalled` when connected
  but silent (`streams.ts:333,378,385,504,520`; `orderflow-streams.ts:101`),
  `retrying` on a drop (`streams.ts:412`). `ratio.ts:145` picks the worst
  stream state for a folded chart. On recovery the worker refreshes the
  tail (`worker.ts:1106,1153`). The chart stays visible and drawing tools
  are disabled when the local drawing server is unreachable
  (`ChartPanel.tsx` `offline()`, `DrawingRail.tsx`).
- **Per-venue state (trading):** `web/src/trade/client.ts` holds `links`
  (`connecting`/`open`/`closed` per venue:network) and `down` reasons;
  each `AccountState` carries `at` (last update). Watchlist rows carry a
  `stale` flag (`WatchlistPanel.tsx:36,87,116,392`).
- **Server health in the footer:** `Health()` in `web/src/app/App.tsx`
  (~line 367) polls `/api/health` every 60 s while visible and shows
  `SERVER`, `NO DB` or `OFFLINE` in the status bar. Texts at lines
  394–397. This watches only the local server, not the internet path.
- **Reconnect path:** native `AppDelegate.swift` has `NWPathMonitor`
  (line 380) and wake/screens observers; **it only posts
  `cloverReconnect` when the path becomes satisfied**, never tells the
  page when the path is lost. `web/src/lib/native-reconnect.ts` listens
  for `cloverReconnect`, `online` and visibility changes; `wake()` in
  `web/src/engine/reach.ts` beats sockets and replaces silent ones; the
  blocked-host list is kept in `clover:unreachable`.
- **Gap for Feature 2:** there is no page-wide "no connection" state, no
  last-data time, and no native offline signal. A captive "connected but
  no data" case shows as chart `NO TICKS`/`RECONNECTING` only, and the
  footer health still reads `SERVER` (it checks the local server).
  Extend `NWPathMonitor` to post both lost and restored, add the page's
  data-freshness state, and reuse the `state`/footer styles.

## C. Shortcuts and Spotlight

- **Build system:** `macos/build.sh` runs `swiftc -O -swift-version 5
  -target <arch>-apple-macos13.0` over `macos/Sources/*.swift` for arm64
  and x86_64, then `lipo`. It links Cocoa, WebKit, UserNotifications,
  Sparkle, AppKit, Carbon, Security, Network. There is no Xcode project
  and no SwiftPM target.
- **App Intents compile?** Yes, in isolation: a test file with
  `AppIntent`/`AppShortcutsProvider` compiled with
  `swiftc -parse-as-library -emit-library -target arm64-apple-macos13.0
  -framework AppIntents` (Xcode 26.4, Swift 6.4.2, SDK has AppIntents).
- **App Intents metadata?** Not with this build as it stands.
  `appintentsmetadataprocessor` exists
  (`/Applications/Xcode.app/.../usr/bin/appintentsmetadataprocessor`).
  Plain `swiftc` accepted `-emit-const-values-path` but wrote no
  const-values file (tried normal and whole-module), so the processor said
  "No swiftconstvalues found" and "Extracted no relevant App Intents
  symbols, skipping writing output": no `Metadata.appintents` bundle. So
  App Actions would not register in Spotlight/Shortcuts without more
  tooling work; the reliable fallback is the **`clover://` URL scheme**
  (register in `Info.plist` CFBundleURLTypes, handle in
  `AppDelegate.application(_:open:)`), usable from the Shortcuts app
  ("Open URLs") and Siri/Quick Actions, and from `open "clover://..."`.
- **Local API for price and alert:**
  - Price: `GET /api/catalog` (compact wire: per venue markets rows with
    `lastPrice`, `changePct`; catalogue cached 30 minutes, refreshed
    every 5 minutes; `bins/server/src/catalog.rs`) or `GET /api/markets`
    (full list). Both are shared market data, open without a session
    (`local.rs` `open_without_session`). `/api/relay/rest` can fetch a
    live ticker. No new endpoint is needed.
  - Create alert: `POST /api/alerts` with
    `{market: "binance-perp:ETHUSDT", condition: "greater"|"less"|"crossing"|"crossing_up"|"crossing_down", price: <positive number>, atPrice?: <current>, style?: <last style>, repeat?: bool, message?: string}`.
    Server validates market (`MarketRef`), condition in the allowed set,
    positive finite price (`alerts.rs` `price()`/`condition()`).
  - Auth: local mode keeps one owner account. The page signs in with
    `POST /api/account/local` (no password from loopback with loopback
    `Host` and `Origin`; otherwise the local password), gets the httpOnly
    `tradoor_session` cookie plus a 16-hex `session` mark and sends
    `x-tradoor-session: cookie` with the cookie (or
    `x-tradoor-owner: <browser id>` before sign-in). Requests without a
    session are refused (observed: `GET /api/alerts` → 400 without
    session; `local.rs`). An intent handled inside the app can run in the
    page (the existing `api.createAlert`, `lastStyle()` default, alert
    panel upsert and notification path), reusing the page's existing
    session; no new key or unauthenticated endpoint is needed. If the
    app is not running, the URL scheme launches it, the handler waits
    for `/api/health` then runs the action in the page once loaded. A
    clear native message reports when the app or server is not ready.

## D. Economic calendar sources (checked live from this Mac on 15 Dec 2026)

| Candidate | Fetch result | Key/account | Format | Terms / licence | Verdict |
| --- | --- | --- | --- | --- | --- |
| Nasdaq unofficial calendar, already in `bins/server/src/econ.rs` | `GET https://api.nasdaq.com/api/calendar/economicevents?date=2026-12-16` with browser headers → HTTP 200 JSON (no rows for that date; running `/api/econ` returns real Nov/Dec events) | none | JSON, per day, US only, fields title/time/actual/consensus/previous; code maps CPI/PPI/FOMC as `core` | Code comment itself says "unofficial"; no published terms found allowing automated use | **Does not clearly meet "terms allow it"** |
| Federal Reserve FOMC page, already in `econ.rs` | `GET https://www.federalreserve.gov/monetarypolicy/fomccalendars.htm` → HTTP 200 HTML | none | HTML (not JSON), FOMC dates only (converted to 14:00/14:30 New York events) | US government public page | Partial only (FOMC dates) |
| Forex Factory community JSON `https://nfs.faireconomy.media/ff_calendar_thisweek.json` | HTTP 200, 17,630 bytes | none | JSON with `title, country, date, impact (Low/Medium/High), forecast, previous`; this week only | community-hosted unofficial feed; no published licence/terms found | Not clearly qualifying |
| Trading Economics, Investing.com, others | not fetched | key / account / scraping | — | — | Rejected |

**Important finding:** the existing server starts `econ::Calendar` at
every launch (`bins/server/src/main.rs:314`) and polls Nasdaq and the Fed
unconditionally, with a **spoofed Chrome user agent**, and neither host is
listed in `docs/NETWORK.md`. That breaks the standing rules (no unlisted
third-party contact; must be OFF by default; must send
`clover-terminal/<version>`). The existing web panel is "US Economic
Calendar" (`web/src/panels/EconPanel.tsx`, `/api/econ`).

No source found meets **all** criteria (free, no key, no account, terms
clearly allow this use, stable, machine-readable, impact levels). So
Feature 4's calendar should use the **fallback** (user-added events +
import from local `.ics` or `.csv`), and the existing third-party calendar
needs a decision (below).

**Funding events:** no new data needed. `funding` table and
`GET /api/funding` hold hourly OI-weighted rates (17,042 rows, 30 days on
this install), with settlement times at 8-hour boundaries (00:00, 08:00,
16:00 UTC) and rates in `%/8h`; the funding heat mode already maps rates
to a diverging colour scale. Markers can be drawn from `/api/funding` with
no new network call.

## E. Portfolio and tax

- **How venue connections and keys work today:** only two trading venues
  exist: **Hyperliquid** and **Lighter**, each on `mainnet` or `testnet`
  (`web/src/trade/protocol.ts` `Venue`). Accounts live only in this
  browser's IndexedDB `tradoor-trade`:
  each secret is encrypted with its own AES-256-GCM key; that key is
  wrapped with a non-extractable WebCrypto key and, optionally, a
  passphrase (PBKDF2-SHA-256, 600,000 rounds); the passphrase key lives in
  the trade worker's memory only while unlocked. The WASM trade worker
  (`web/src/trade/trade-worker.ts`, `web/src/trade/venues/{hl,lighter}.ts`,
  `web/src/trade/hyperliquid.ts`, `lighter-signer.ts`) decrypts a key for
  one signature and wipes it. **No key is ever sent to the server**; the
  server has no endpoint to receive one. Accounts can also be **watch-only**
  (address only, no key).
- **Which venues return balances, positions and fills:** both Hyperliquid
  and Lighter return, through the existing worker connection, an
  `AccountState`: `value`, `marginUsed`, `notional`, `withdrawable`,
  `positions[]` (`coin, size, entry, value, pnl, roe, liquidation,
  leverage, cross, margin, funding`), `orders`, `fills[]` (`coin, price,
  size, buy, time, dir, pnl, fee, oid, tid, crossed, cloid`) and `at`.
  Watch-only accounts return positions and fills read-only (Lighter hides
  orders without a key). No other venue (Binance, Bybit, OKX, etc.) has an
  account connection: they are market-data venues only. A portfolio view
  must show them as "not supported" and list connected/unsupported venues
  with per-venue status and last-updated time.
- **Data for tax:** `journal_trade` (server) holds hand-added journal
  trades and trades synced from real fills by `web/src/trade/journal-sync.ts`
  (`tripsOf`: rounds a position from flat to flat; source, market, side,
  entry, qty, openedAt, exit, closedAt, fees, leverage). The journal Trade
  has `fees`, `entry`, `exit`, `qty`, `side`, `legs`, `fills` (entry/add/
  take/cut/stop/target/hand with price/qty/at), `status`, `openedAt`,
  `closedAt`; **no funding field**. Paper trades live in `training_trade`
  with `pnl`, `fees`, `funding`, `reason`, `opened_at`, `closed_at`
  (server paper engine; Binance BTC/ETH/SOL perps; excluded by default).
  Real fills live in the browser worker's `AccountState.fills` (with
  `pnl` and `fee` per fill; realized funding is carried on the position's
  `funding` field). There is no spot trading or spot lot data in the app:
  everything is perpetuals.
- **What "closed trade" means in the data:** for the journal: status
  `win`/`loss`/`closed`/`breakeven` with `exit !== null` (`isClosed` in
  `web/src/journal/model.ts`); realized P&L from entry/exit/side/qty/fees.
  For synced trips: a position from flat back to flat, fees summed per
  fill (FIFO by fill time within the trip). For paper: a `training_trade`
  row from first fill to flat, with realized `pnl`, `fees`, `funding` and
  `net`. For real venue fills: per-fill `pnl` and `fee`; funding paid or
  received is the position's `funding` (and training's `funding` column).
  No spot lots exist.
- **Tax export data limits:** the audit should not promise country rules.
  Show the file as "a data export, not tax advice". Cost-basis methods
  (FIFO default, LIFO, average cost) need individual lot fills; the
  journal stores round-trip trades and a fills array (partial exits as
  legs/fills), while venue fills are in browser memory/IndexedDB only.
  Paper (`training_trade`) is excluded by default and shown separately.
  An empty year must produce a valid CSV with headers and no rows.
- **Hand testing with read-only API keys:** add a Hyperliquid or Lighter
  account in Settings → Trading accounts as **watch only** (address, no
  key), or import a read-only API key; the Portfolio panel then reads
  that venue's existing connection. No other venue can be connected today.

## Decision points for the user

1. **Existing economic calendar and new network calls / terms
   (Feature 4).** The app already polls Nasdaq's unofficial calendar and
   the Fed's page at every server start, with a browser user agent, and
   neither is in `docs/NETWORK.md`. This conflicts with the ground rules
   (unlisted third-party contact, not OFF by default, wrong user agent),
   and Nasdaq's unofficial API has no terms that clearly allow this use.
   Choose one:
   - **A (recommended):** build Feature 4's calendar as the fallback
     (manual events + local `.ics`/`.csv` import) and stop the server
     from calling Nasdaq/Fed by default; either remove the existing
     US Economic Calendar panel or make its third-party polling an
     explicit opt-in that is OFF by default, sends
     `clover-terminal/<version>`, and is listed in `docs/NETWORK.md`
     with the terms risk stated.
   - **B:** keep the existing Nasdaq/Fed calendar panel as the calendar
     source, but make it opt-in (OFF by default), change its user agent
     to `clover-terminal/<version>`, and list it in `docs/NETWORK.md`
     (accepting the unofficial-terms risk); still build funding markers.
   - **C:** disable/remove the third-party economic calendar entirely and
     keep only the local fallback.

No decision is needed for Features 1, 2, 3 and 5: all are local or use
existing connections/endpoints. Feature 3 will use the `clover://` URL
scheme fallback (App Intents metadata could not be produced with the
current `swiftc` build), using the page's existing authenticated alert
path and the open `/api/catalog` price, with no new key.
