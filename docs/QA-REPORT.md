# QA report — Clover Terminal five-feature batch (2026-12-15)

All live tests used a throwaway data folder (`CLOVER_DATA_DIR=/tmp/clover-qa-data`) and a non-persistent WKWebView profile (`CLOVER_EPHEMERAL_WEB=1`). The user's real data folder was not modified by these tests. Nothing below is marked passed unless it was run; "not tested" means not run.

## What was tested in the running app

### Feature 4 — funding markers and calendar
- Opened the built app on the throwaway folder; clicked **Funding events** in the chart toolbar next to **Heatmap**. Button turned on (green).
- Inserted three test funding rows at 8-hour settlement boundaries into the throwaway database: `1797264000000 → 0.025`, `1797292800000 → -0.015`, `1797321600000 → 0.01`.
- Raw `GET /api/funding?coin=BTC&step=3600000&from=…` returned 21 settlement rows; the last three were `(1797264000000, 0.025)`, `(1797292800000, -0.015)`, `(1797321600000, 0.01)`.
- On the chart, vertical dashed markers appeared at settlement times with labels at the bottom in the funding heat colour scale. Screenshot: `docs/screenshots/qa/funding-markers-chart.png`. Marker labels overlap when zoomed far out (e.g. the 7-day view); at normal zoom labels are readable (e.g. `+0.0250%/8h`). **Partial**: three markers were visible and matched the raw values, but the screenshot shows dense overlapping labels at wide zoom. Label overlap remains a polish issue.
- Opened **US Economic Calendar** through Commands → `calendar` → "US Economic Calendar — as a tab". Panel showed the online toggle OFF with the note "Online US calendar is off. Add events by hand or import a local .ics or .csv file." and the host note (api.nasdaq.com and federalreserve.gov). Screenshot: `docs/screenshots/qa/calendar-panel.png`. Clicking the toggle turned the online feed ON and the panel showed US events ("CPI, PPI, FOMC", "Reading 53 more days"). So the honest `clover-terminal/<version>` user agent worked against Nasdaq in this test.
- **Not tested:** adding a manual event through the panel inputs (one attempt was made but the field was not confirmed filled; not counted), `.ics`/`.csv` import valid/empty/damaged, online failure state, calendar markers on the chart for local events, and the full overlap of funding + calendar markers.

### Feature 1 — backups (backend API live on throwaway server)
- `POST /api/account/local` gave a session; `POST /api/backups` created `clover-backup-2026-12-15-10-46-34-manual.cloverbackup` (2177 bytes) with schema 66 and included tables (workspace 0, drawing 0, alert 0, …).
- `GET /api/backups` returned 1 snapshot, schemaVersion 66, config `{auto:true, keepDays:14, keepLast:10}`.
- Copy corrupted (payload edited): `POST /api/backups/restore-file` returned `{"error":"The backup file is damaged: its checksum does not match."}`.
- `POST /api/backups/local` with reason `quit` returned `{"skipped":true}` because a snapshot already existed today; with reason `before update` created `clover-backup-2026-12-15-10-47-06-before-update.cloverbackup`.
- Regex scan of `/tmp/clover-qa-data/data/Backups/*` for `privateKey|secretKey|apiSecret|mnemonic|BEGIN PRIVATE KEY` found no matches.
- **FAILED then fixed:** `POST /api/backups/restore` for a valid snapshot returned `{"error":"workspace: error serializing parameter 0"}` (Postgres could not bind a text parameter to `$1::json`). Fix: cast `$1::text::json` in `bins/server/src/backup.rs`. A safety snapshot was created before the failure (3 files present). Live retest after rebuild is **not done**.
- **Not tested live:** Settings → Backups screen through the real buttons (Back up now, snapshot list, Restore, Delete, Show in Finder, Restore from file…), wiping each category via its UI button and comparing counts, automatic pre-delete snapshots from the real destructive buttons, File → Back Up… / Restore from Backup…, app-update snapshot via Sparkle dialog, quit snapshot via normal Quit.

### Feature 2 — window and offline
- **Not tested live:** Wi-Fi off/on and exact footer text, feed-stalled state, chart OFFLINE badge, Reconnected toast, full-screen enter/exit, small/large resize, second display, Settings labels at small size. Stage Manager and sleep/wake remain untestable.

### Feature 3 — shortcuts
- **Not tested live:** `clover://price/ETHUSDT` and `clover://alert?...` with the app open and closed; alert creation and native notification.

### Feature 5 — portfolio and tax
- Unit tests passed earlier (6 tests: tax ledger FIFO/LIFO/average, empty years; portfolio summary fixture). **Not tested live:** Portfolio panel through UI (fixtures/real venues), Tax export dialog, CSV/printable download.

### Earlier features smoke test
- **Not tested in this pass:** Layouts menu, hotkey, notifications, correlation, library, quit.

## Item 5 — network hardening and brand check
- Removed `https://tradoorterminal.com/api` comparison from `bins/server/src/history_import.rs`; manual Coinalyze import kept with user-supplied key in `CLOVER_HISTORY_KEY`.
- `push.rs` default VAPID subject no longer uses a tradoor hostname.
- About panel source URL line removed (source is in the bundle's SOURCE.txt via Help → Source Code).
- `macos/brand-check.py` now fails on any hostname containing "tradoor", in text and in binaries.
- DNS-over-HTTPS: setting added (`GET/PUT /api/network/doh`, saved in `app_setting` key `doh_enabled`, default on) and a Settings → General row. **Setting toggle not tested live.**
- Universal build and brand-check output are in the final report.

## Retest note (after rebuild with restore SQL fix)
The universal build succeeded and brand-check passed. A live retest of `POST /api/backups/restore` was attempted on the throwaway folder, but the test instance's PostgreSQL stopped during that launch (`connection to server` errors, `shutting down` in the throwaway log), so the retest could not be completed. The restore fix is compiled but **not confirmed live**. Newer-schema refusal is covered by the unit test; live check was blocked by the same database stop.
