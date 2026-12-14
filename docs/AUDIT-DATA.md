# Audit: data for funding/OI heatmap, correlation, layouts and Frost Scripts

Date: 14 December 2026. State: audit only. Nothing was built from this
audit at audit time. Nothing in the app was changed by this document.

How this audit was done: the code was read. On 14 December 2026 the app was
not running (`curl` to `/api/health` on 127.0.0.1:8080 was empty, and no
Clover process was found), so no live read of the running app was possible.
Numbers that need a running server or a live database — how many markets are
tracked right now, how deep the locally stored history goes for each coin —
are marked "not checked live". Everything else is from code, migrations and
the existing docs (`docs/NETWORK.md`, `docs/architecture.md`).

Live check on 14 December 2026 (Step 0, app started read-only):

- Tracked markets: **0 rows** in `tracked_market` (0 enabled). The recorder
  on this install therefore keeps no candles current. The disk archive holds
  only series files: 37 `.tdc.gz` files under `series/index/IHSG/1d/`
  (1990–2026). There are no venue candle partitions on disk.
- Live `/api/history`: `{"markets":[]}` — empty. The endpoint lists markets
  that have an on-disk manifest; this install has none for venues, so the
  list is empty. This confirms zero tracked/archived venue markets.
- Funding depth on this install: BTC/ETH/SOL/XAU, 964–966 hourly rows each
  in the `funding` table, 2026-11-14 to 2026-12-14 (30 days, as coded).
  Archive files: 13 files under `metrics/funding/` (months 2026-11/12).
- OI depth: BTC/ETH 15 venues, 50,651 rows each, 2026-11-09 to 2026-12-14
  in the table; SOL 13 venues, XAU 6 venues. Archive files: 57 under
  `metrics/open-interest/`, BTC hourly back to **2025-12** (about 12.5
  months). Live `/api/funding` and `/api/open-interest` with
  `coin&from&to&step=<ms>` return real series (verified).
- `/api/heatmap/markets` live: Binance perp BTCUSDT/ETHUSDT/SOLUSDT,
  `keptDays:365`.
- `/api/community` live (no auth): HTTP 200 `{"scripts":[]}`. Code check:
  `bins/server/src/scripts.rs` `community()` reads only the local
  Postgres `frost_script`/`account_username` tables. It makes no outbound
  call and contacts no Tradoor-hosted service. See `docs/NETWORK.md`.

For each feature: what data exists, what is missing, what it would cost,
whether it can be built without new network calls or new paid services, and
the recommended design.

## A. Funding rate, open interest, and the existing heatmap

### What data exists

**Open interest (OI).** A server recorder (`bins/server/src/open_interest.rs`)
polls REST every 15 seconds on 15 venues: Binance USDT and USDC
spot-marginated perpetuals and USD coin-marginated, Bybit USDT/USDC/USD, OKX
USDT/USD, Deribit (BTC/ETH only), Hyperliquid (one `metaAndAssetCtxs` call for
all coins), BloFin, Bitfinex, Kraken, HTX USDT/USD. A venue that does not list
the coin is retried after 10 minutes. Rows go to the `open_interest` table
(`migrations/V3__open_interest.sql`): one row per minute per coin per venue,
the current minute overwritten with the last reading. Backfills on start:
Binance about 29 days at 5-minute steps, Bybit 5-minute plus hourly for about
365 days, OKX 5-minute plus hourly for about 55 days. Deribit, Hyperliquid and
BloFin publish no OI history, so they start at zero and grow.

Retention is layered. Minute rows are kept 7 days, thinned to 5-minute rows up
to 35 days, then to hourly rows up to 400 days; older hourly rows are filed to
gzipped files under `{data}/metrics/open_interest/{COIN}/{step}/` and deleted
from the table (`archive.rs`). The API (`GET /api/open-interest`) reads table
and files together, folded to the step the chart asks for (1m–1d). Coins come
from the `TRADOOR_OPEN_INTEREST` setting (default `BTC,ETH,SOL,XAU`) plus any
perp coin a chart has asked for (`open_interest_coin` table), at most 40
coins. The chart study (`web/src/engine/open-interest.ts`) already draws this
on the chart and refreshes every 30 seconds.

**Funding rate.** A second recorder (`bins/server/src/funding.rs`) polls every
60 seconds on 5 venues: Binance USDT, Bybit USDT, OKX USDT, Deribit (BTC/ETH
only), Hyperliquid. Each venue's rate is normalised to percent per 8 hours and
combined into one rate per coin, weighted by that venue's latest OI (a reading
older than 2 hours is ignored). Rows are one per minute in the `funding` table
(`migrations/V60__funding_and_liquidation_history.sql`), with a 30-day
settled-rate backfill at hourly steps from Binance/Bybit/OKX/Hyperliquid
history endpoints, weighted by hourly OI. Retention and filing are the same as
OI: 7 days minute, 35 days 5-minute, 400 days hourly, then files read by the
API (`GET /api/funding`). Separately, the web backtest library
(`web/src/lib/funding.ts`) reads settled funding for 8 exchanges direct REST
(long history on Binance/Bybit/Hyperliquid, about 3 months on OKX).

**The existing heatmap is an order-book heatmap.** The browser storage key
`tradoor-heatmap` is an IndexedDB database (`web/src/engine/heat-store.ts`,
store `hours`, keyed `[market, hour]`). What it shows today is resting order
book depth — how much size sits at each price level over time, drawn under the
candles (`web/src/components/Heatmap.tsx`, `web/src/engine/heat-worker.ts`).
It is **not** liquidations, **not** funding, and **not** OI. Two sources feed
it:

1. The browser itself samples the live book of any shown market every 3
   seconds while a chart has the heatmap on, and keeps the samples as deflated
   hour records (default 7 days, set in the heatmap settings).
2. The server records Binance perp BTC/ETH/SOL books itself (REST snapshot +
   `depth@500ms` stream, sampled every 3 seconds) into `heatmap_block`
   (`migrations/V46__heatmap.sql`): 3-second columns kept 7 days, minute
   columns 365 days, served at `GET /api/heatmap` folded to the chart width.

The heatmap also has an Aggregate mode that sums the same coin's books from
other exchanges.

Frost Scripts can already read the recorded series: `oi`, `funding`,
`liquidations(-usd)`, `longshort(-binance|-bybit|-okx)`, each optionally with
`:COIN` (`web/src/engine/served.ts`), folded to chart bars.

### What is missing

- There is no funding *panel or study* on the chart. Funding exists only as
  Frost series input (`close("funding")`) and as backtest cost.
- There is no funding/OI *heatmap* anywhere. The existing heatmap shows the
  book, not funding or OI colour over time.
- Per-venue funding history before the 30-day backfill is not stored: the
  `funding` table holds one OI-weighted rate per coin, not per venue. A
  per-venue funding heatmap for old dates would need new storage or new
  fetches.
- Funding and OI depth is small: 30 days backfilled for funding, up to ~400
  days filed hourly for OI (Bybit hourly ~365 days is the deepest venue
  backfill). Live on this install: funding 2026-11-14→2026-12-14 (30 days);
  OI table from 2026-11-09, BTC hourly files back to 2025-12.

### What it would cost

Data is already paid for. The recorders run whether a chart is open or not:
OI is about 15 venues × 40 coins worst case per 15-second poll (most coins are
listed on far fewer venues, and Hyperliquid is one call for all coins), and
funding is 5 venues × up to 40 coins per minute. Adding a heatmap *view*
costs only local reads: a funding/OI heatmap can reuse `GET /api/funding` and
`GET /api/open-interest`, folded to chart width exactly as `/api/heatmap`
already folds book columns (max 4000 columns per reply). CPU cost is the same
shape as the book heatmap: one colour decision per column per price row, done
in the existing heat worker pattern. No price-axis book data is needed for a
funding/OI heatmap; a column per bar (or per hour) is enough, which is far
cheaper than the 3-second book tape.

### New network calls or paid services?

**No new network calls and no paid services are needed** for the recommended
design. The data already flows: server recorders → tables/files →
`/api/funding`, `/api/open-interest` → chart. The page already lists funding
under `funding.ts` direct-REST for backtests; a chart heatmap should use the
server endpoints instead, which are already in use by the OI study. Any change
to the poll list (new venues, faster polls) must be listed in
`docs/NETWORK.md` first, per the standing rule.

### Recommended design

- Add a "funding/OI heat" mode to the existing heatmap feature rather than a
  new heatmap: the same canvas-under-chart, with columns coloured by funding
  rate (and optionally OI change) per bar, fed by `/api/funding` and
  `/api/open-interest` folded to bar width. Reuse the heat worker's picture
  approach; do not touch the book tape or the `tradoor-heatmap` store.
- Show one coin-level funding rate (the OI-weighted one already stored). Do
  not promise per-venue funding history before the 30-day backfill.
- Optionally use Hyperliquid's `fundingHistory` (max 500 rows per call) to
  extend one venue deep — only as a listed change in `docs/NETWORK.md`, and
  only if wanted. Not needed for version one.
- Keep the book heatmap unchanged. Name the modes clearly in the UI
  ("Book heat" vs "Funding heat") so users do not confuse the two.

## B. Correlation

### What data exists

**Candles for many symbols.** The candle archive on disk is the source of
truth: immutable partition files under `/data/{venue}/{SYMBOL}/…` with a
manifest per market (`/api/history` reports `from/to/rows/bytes/files` per
market and base). Minutes are the stored base; 1h/1d are rolled up. Exchanges
with five years of history (Binance, Bybit, OKX, Bitfinex, dYdX, Coinbase,
Kraken, HTX, BingX, Bitunix) were backfilled by `bins/backfill`. Markets not
in the archive are fetched by the page per chart over REST, paging back in
chunks (page limits in `web/src/engine/exchange-rest.ts`, e.g. Binance perp
1500 bars, Bybit perp 1000, OKX perp 100, Hyperliquid perp 5000; default 999).
The browser caches fetched closed months in IndexedDB `clover-candles`
(default cap 500 MB, evicts the least recently read).

**Recorder coverage.** The recorder (`bins/recorder/src/main.rs`, every 600
seconds) keeps candles current only for enabled rows in `tracked_market`.
Rows are seeded only by `bins/backfill --track` (which calls `db.track()`
after a successful download) or by hand in the database. So, to answer the
question directly: **no, the recorder does not keep candles for symbols the
user has not opened** — unless such a symbol was backfilled with `--track`.
A symbol first opened in a chart is fetched live over REST and cached in the
browser, but it is not added to `tracked_market` by opening it. Live on this
install: 0 tracked markets.

**Correlation today.** There is no correlation panel in the web app. Frost has
a built-in two-series `correlation(x, y, n)` (`crates/frost-script`,
`Keep::Correlation`): Pearson correlation of two series over a window `n`,
computed per bar over `O(window)` summed values, with the step budget charged
the window length (`wa.len` steps per call). A script can request other
markets' series from the host (up to `MAX_MARKETS = 40` markets), and the host
loads them from the archive or REST.

### What is missing

- No multi-symbol correlation view (matrix or rolling ranking).
- No guarantee of local history for arbitrary symbol sets: for symbols not in
  the archive and not browser-cached, the first correlation run must page
  REST per symbol and is subject to each venue's rate limits (spacing is
  already applied for Bitget/OKX/BingX in `exchange-rest.ts`).

### What it would cost

Pairs grow as `n(n-1)/2`: 10 symbols → 45 pairs, 30 → 435, 50 → 1,225.

Compute is not the problem. A Pearson correlation over a window `W` is one
pass of `O(W)` additions per pair. Even naive recomputation each bar is fine
at these sizes: 50 symbols × 1,225 pairs × `W` = 500 bars is about 600k
multiply-adds per update step — trivial next to rendering. The Frost engine
already proves this shape: its `correlation()` charges the window length in
steps and the whole script budget is 40M steps per run.

Data volume is the real cost, and it depends on where the symbols live:

| Lookback | Bars/symbol | 10 symbols | 30 symbols | 50 symbols |
|---|---|---|---|---|
| 1h × 2000 bars (~83 days) | 2,000 | 20k bars | 60k bars | 100k bars |
| 1d × 730 bars (2 years) | 730 | 7.3k bars | 21.9k bars | 36.5k bars |
| 1d × 365 bars (1 year) | 365 | 3.7k bars | 11k bars | 18.3k bars |

As raw numbers that is small (a bar is ~6 doubles, so 100k bars ≈ 5 MB in
memory). The expensive part is *getting* bars that are not local: 50 symbols ×
2000 1h bars over REST is 100k bars through per-venue page limits and spacing
— minutes of requests on rate-limited venues, and OKX perp (100/page) would
need 20 pages per symbol. Symbols already in the archive or the browser cache
cost local file/IndexedDB reads only, i.e. close to zero network. CPU for the
matrix itself: negligible.

### New network calls or paid services?

**No paid service is needed. New network calls: none for archived/cached
symbols; the same already-listed REST candle fetches (`exchange-rest.ts`,
listed in `docs/NETWORK.md`) for symbols not yet local.** A correlation
feature must not add a new endpoint or a new external service. If it pages
REST for many symbols at once, that behaviour needs a line in
`docs/NETWORK.md` (the fetches themselves are already listed).

### Recommended design

- Compute correlation in the page (TypeScript/worker), not on the server:
  load each symbol's closes at the chosen timeframe (1h, 1d), align by time,
  and compute Pearson over a rolling window per pair. This matches how Frost
  `correlation()` and the candle engine already work, and the step-count
  experience shows the cost is fine.
- Cap the symbol count at 50 and the window bars; show progress while loading
  symbols that are not local yet. Reuse the existing archive/cache first
  (`Series` in `engine/history.ts` already does archive-then-REST), so
  repeat runs are local.
- Offer symbols from the existing watchlist/catalogue, same-venue perps by
  default (one venue keeps alignment and page limits simple).
- Do not extend the recorder automatically. If a "keep these symbols recorded"
  option is wanted later, it is a new `tracked_market` write via the existing
  backfill `--track` path — a separate decision, and it must be visible to
  the user because it adds permanent REST polling every 10 minutes.

## C. Layouts, drawings and Frost Scripts

### What data exists, and where it is stored

**Layouts (workspaces).** A layout is one `WorkspaceDoc` JSON document:
panels, links, theme, timeframes, sync settings, study defaults, desktops
(`web/src/workspace/model.ts`). It is stored twice: in browser localStorage
(key `workspace`, plus a `workspace-owner` stamp and the `clover:` prefs
prefix) and mirrored to the server `workspace` table (id `default`, bumped
`version` per write, optimistic concurrency with a 3-way merge in
`desktops.ts`). Named saved layouts are extra rows in the same table via
`/api/workspaces` (list returns id/name/version/updatedAt). The doc is
validated on the server by `validate()` in `model.ts`: panel types, market
and timeframe checks, watchlist filtering, and length caps (backtest JSON
≤64k chars, heat settings ≤2000 chars, dropdowns checked against known
values).

**Drawings.** Hand-drawn chart markup lives in the server `drawing` table
(`migrations/V1__init.sql`, later `V4__owners.sql` adds `owner`, `V5` adds
`chart` in candles/tpo/training), scoped by owner + market + timeframe +
chart kind, served at `/api/drawings`. Points and style are JSONB, validated
by the server (`drawings.rs`).

**Frost Scripts.** Account scripts are rows in the `frost_script` table
(`migrations/V38__frost_script.sql`, `V40` adds public/community fields):
source text, name, owner, a `checks` flag, and moderation fields
(`removed_at`, `removed_why`). Served at `/api/scripts` (account required)
and `/api/community` for public ones. The browser keeps a copy in localStorage
(`frostScripts`, `{who, scripts[]}`); the server is the source of truth.
Built-in scripts ship with the app (`formula-sources`, ids `fx-…`). Scripts
are checked server-side with the frost crate in bounded threads before they
are saved. Script alerts also run server-side (5M steps).

**What already exists for save/load/export/import:**

- Layouts: named save/load via `/api/workspaces`, and **file export/import
  already exists** in `LayoutsMenu.tsx`: Export downloads the whole doc as
  `clover-{slug}.json`; Import parses JSON, runs `validate()`, asks the user
  to confirm, and deliberately keeps the current watchlists
  (`keepWatchlists`).
- Drawings: save/load/delete via `/api/drawings`. **No file export/import.**
- Frost Scripts: save/load via `/api/scripts`, public sharing, and "use this
  script" seeding from the community copy (`FormulaEditor` seed prop).
  **No file export/import, and no download/Blob path for scripts or drawings
  was found** in the editor or a web-wide search (only layout JSON, backtest
  CSV, PnL/card PNG and chart capture download files today).

**Secrets.** The `WorkspaceDoc` fields contain no API keys. Trade keys live
separately in an encrypted IndexedDB vault (`tradoor-trade`,
`web/src/trade/keystore.ts`, touched only by the WASM worker). The layout
export therefore carries layout data only — but this must stay true by
construction: any new export must build its file from an explicit field list,
not from a raw storage dump.

### What a Frost Script can and cannot do

A Frost Script runs in its own WASM module and imports nothing. It cannot
touch the network, the filesystem, the DOM/page, browser storage, or the
account. Limits (`crates/frost-script/src/lib.rs`): source ≤40,000 chars,
≤12,000 tokens, lookback ≤5,000 bars, ≤40 markets, ≤32 lists of ≤5,000 items,
40M steps per run (about 1 second), drawings ≤50, lines 500, labels 500,
boxes 200, plots 32, inputs 40, alert text ≤1000 chars, and no looking more
than 500.0 into the future. What it *can* do: read chart candles, higher
timeframes, other markets' series, and server-recorded series (`oi`,
`funding`, liquidations, long/short ratios) supplied by the host; draw on the
chart; emit plain-text alerts; and, in strategy mode, backtest orders with
fees, slippage, funding payments and liquidation simulation. So a script can
do a great deal *inside* the chart and nothing outside it.

### What is missing

- No file export/import for Frost Scripts (share a script as a file, or back
  up a script library).
- No file export/import for drawings.
- Layout import exists, but there is no "show me what this file would change"
  summary beyond the confirm prompt, and no script-source preview step — an
  imported script today can only arrive via the community copy path, which
  seeds the editor rather than running it.

### What it would cost

Very little. These are small JSON/text documents: a layout doc is kilobytes
(the caps above bound it), a Frost Script is at most 40,000 chars, drawings
are point arrays. Export is a download (`Blob`) — the layout export already
does exactly this. Import is parse + `validate()` + a prompt. The only real
cost is user-interface care: showing the imported source, and listing what a
layout file would replace. No server change is strictly needed for script
file import: the imported text can be seeded into the editor and saved
through the existing `/api/scripts` path after the user confirms.

### New network calls or paid services?

**No.** Export/import of files is local. Saving an imported script or layout
uses the already-listed `/api/scripts` and `/api/workspaces` endpoints. No
new service, no new endpoint required for version one.

### Recommended design

- **Layouts:** keep the existing Export/Import JSON. Before applying an
  import, show a short summary (panel count, markets, desktops) next to the
  confirm, and keep the current behaviour of preserving watchlists. Run the
  import through `validate()` as today. Never export secrets: build the file
  from the `WorkspaceDoc` field list only, and run a denylist check (no
  key/secret/token-shaped fields) before writing the file.
- **Frost Scripts:** add Export (download the source as a `.frost` text file
  with the script name in a comment header) and Import (read a text file into
  the editor as an untrusted draft). An imported script must be shown in the
  editor first, must pass the existing server-side check (40,000 chars,
  token limit, compile) before it can be saved, and must never run or be
  saved automatically on import. This matches the later-build rule: never run
  an imported script without showing it to the user first.
- **Drawings:** add export/import as a JSON file scoped by market/timeframe/
  chart kind, validated by the same server rules (`drawings.rs`) on import.
  Import creates new drawings under the current owner; it must not overwrite
  existing drawings silently. This is optional polish; layouts and scripts
  are the higher-value pair.
- All imported files are untrusted input: size caps before parse, strict
  `validate()`, no execution, no silent overwrite, and no secret fields in
  either direction.

## Cross-cutting notes for the later build

- **Network:** all three features can be built with zero new network calls
  and zero paid services, provided correlation prefers the archive/browser
  cache and pages REST only through the already-listed candle fetches, and
  the funding/OI heatmap reads the already-listed `/api/funding` and
  `/api/open-interest`. Any addition (faster polls, new venues, a server-side
  correlation endpoint) must be listed in `docs/NETWORK.md` first.
- **Migrations:** none of the three needs a database change for version one.
  If per-venue funding history or automatic recorder tracking is ever
  wanted, add a *new* migration; never edit an existing one.
- **Imports are untrusted:** validate every imported layout/script/drawing
  file, show an imported script's source to the user before it can run or
  save, and keep secrets out of every exported file.
- **Naming:** `tradoor-heatmap` and `tradoor-trade` are internal IndexedDB
  names. Renaming them would orphan existing user data, so they stay; they
  are never user-visible. `brand-check.py` must still pass, and any edited
  Tradoor file must be marked "MODIFIED by Clover Terminal".
- **Live check:** the three runtime items above are now filled in (Step 0,
  14 December 2026). Tracked markets 0; funding 30 days; OI hourly files to
  2025-12; `/api/history` returns `{"markets":[]}`.
