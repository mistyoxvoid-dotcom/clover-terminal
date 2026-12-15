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

## Correlation matrix (audit feature C)

No new outbound connection and no new endpoint. The Correlation panel reads candles through the existing archive/cache-first `Series` (`web/src/engine/history.ts`): local archive partitions via the bundled server on 127.0.0.1, then the browser candle cache, then the existing REST relay paths (`/api/relay` to the venue) one symbol at a time with a progress indicator and a Cancel button. Lookbacks are 100–1000 bars, so a Binance-perp symbol costs one page (limit 1500) at 1h or 1d; other venues page at their existing limits. Symbols are not added to the recorder automatically and nothing is written to the server beyond the workspace copy of the panel itself (symbol list, timeframe, lookback). Correlation is computed in the page from the closes already loaded.

## Outbound host audit (Clover Terminal, 2026-12-15)

Read from the server, recorder and web bundle, and observed with `lsof` on the running app. All market-data contacts are the terminal's core function; they send only the watched symbol names and user agent `clover-terminal/<version>` (except where noted). None sends account, keystroke or personal data.

| Host / service | Who contacts it | Purpose | Default | Can the user turn it off |
|---|---|---|---|---|
| Exchange REST/WS hosts (Binance fapi/api/data.vision/dapi, Bybit, OKX, Bitget, Deribit, Hyperliquid, Lighter mainnet+testnet, Gate, Aster, HTX, Bitfinex, Kraken, Coinbase, Bitstamp, BingX, Blofin, Bitunix, Upbit, Bithumb, KuCoin, Crypto.com, HashKey, MEXC, WooFi/Orderly, Poloniex, Nado, Coinalyze) | server + web page | candles, order books, funding, open interest, liquidations, flows, catalog | on when the matching market is watched / recorded | remove the market or disconnect the network |
| Yahoo Finance (`query1.finance.yahoo.com`, ^JKSE) and stablecoin/index sources (`llama.fi`, CoinGecko/CoinMarketCap where enabled) | server | index series and stablecoin supply | on for enabled index widgets | close the widget / disable in Settings |
| DNS-over-HTTPS (`1.1.1.1/dns-query`, `8.8.8.8/resolve`) | server | resolves exchange hosts when system DNS fails | on | system setting, not app |
| Nasdaq (`api.nasdaq.com`) and Federal Reserve (`federalreserve.gov`) | server | US economic calendar | **off by default now**; opt-in in the Calendar panel, saved in `app_setting` (migration V66) | yes (checkbox) |
| Apple/Google/Mozilla push endpoints (`web.push.apple.com`, FCM, Mozilla autopush, Windows WNS) | server | browser push notifications | only when the user subscribes a device | unsubscribe in Settings |
| Telegram (`api.telegram.org`, `t.me`) / Discord (`discord.com`) | server | notification mirror | only when keys are configured and enabled | clear keys / disable |
| `tradoorterminal.com/api` and `TRADOOR_HISTORY_KEY` Coinalyze | manual CLI `import-history fetch` only | manual history import | off | do not run the CLI command |
| `huggingface.co` etc. | web page links only | documentation links | not fetched | - |

Notes:
- The economic calendar was previously fetched unconditionally at boot with a spoofed browser user agent. It is now opt-in, OFF by default, sends `clover-terminal/<version>` with no origin/referer spoofing, and shows "Calendar feed unavailable" when the server cannot read it. Nasdaq's terms have not been confirmed to allow this use; the risk is stated at the checkbox.
- No outbound contact includes user data beyond the watched market symbols and version user agent. Keychain values and the trading-key vault never leave the Mac.

## Additions (2026-12-15, second pass)
- DNS-over-HTTPS (`https://1.1.1.1/dns-query`, `https://8.8.8.8/resolve`) is now a setting: Settings → General → **DNS-over-HTTPS**, saved in `app_setting` (`doh_enabled`). Default: on. Off means the system resolver is used for exchange names too. API: `GET/PUT /api/network/doh`.
- The `https://tradoorterminal.com/api` comparison path and the `TRADOOR_HISTORY_KEY` environment name were removed from the shipped server. The manual `import-history fetch` CLI keeps Coinalyze with a key the user supplies in `CLOVER_HISTORY_KEY` (never on automatically).
- `macos/brand-check.py` now fails on any hostname containing `tradoor`, in text and in binaries, even inside a permitted credit.

## Update (2026-12-15, latest pass)
- DNS-over-HTTPS is listed here as required: the server resolves exchange names via `https://1.1.1.1/dns-query` and `https://8.8.8.8/resolve`. This can be turned off in Settings → General → **DNS-over-HTTPS** (saved as `app_setting.doh_enabled`, default on); turning it off means the system resolver is used instead. API: `GET/PUT /api/network/doh`.
- The About panel source URL and the Help → Source Code item currently point at a placeholder (`https://example.invalid/clover-terminal`); they are replaced with the real Clover repository URL before shipping (see `docs/RELEASING.md`). No network call is made to the placeholder in normal use.
