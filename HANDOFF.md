<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Handoff — Clover Terminal (macOS)

State at the last commit on `main`: the funding and open interest
alerts feature (`384ccd9`) and its trigger guard (`cb5f600`) are
the newest commits, on top of `041751e` (messenger bait) and
`e1f1639` (correlation Enter). The four small items below them are
on top of
them, on top of audit feature C (correlation
matrix panel), feature B (script and drawing library), feature A
(funding/OI heat mode) and Step 0 (`fc706ce`, live audit numbers and
`/api/community` local-only confirmed). All three audit features of
that batch are built and committed, one commit each. Feature 9
(journal analytics) is under them. Nothing is pushed. A final
verification pass then clean-built from `1e1cd15` and re-tested
every item in the running app; results are in the "Final
verification" section below. The four small items that followed
changed feature code; their results are in the "Four small items"
section below.
The five native features are committed one per commit on top of the
earlier brand/profile work, with a review fix on top. Feature 5 is now
Working: the user hand-tested the recorder on a real keyboard
(Control+Option+G shown as `⌃⌥G`; hiding and showing from another
app worked). A legacy-modifier fix (shortcuts saved as Carbon bits
before the flag change still work) follows this state; its commit
is the newest one below when present.

## Commits (newest first)

- `cb5f600` Guard fix — Refuse a page-reported trigger on a funding
  or open interest alert. The trigger endpoint now answers 400 for
  one, so a stale page can never fire it on price.
- `384ccd9` Funding and open interest alerts — the server checks the
  recorded funding and open interest rows every 20 seconds
  (`metric_watch`, migration V65) and fires through the shared
  trigger path. See FEATURES.md row D.
- `041751e` — Refuse messages that pose as the old brand's support
  too. The messenger bait list now also names the old brand.
- `e1f1639` — Add a pasted symbol list to correlation on Enter.
  A list on Enter appends to the symbols, like a paste.
- `03ccc50` Item 3 follow-up — Never name a saved chart picture
  from a different chart. The native answer no longer falls back
  to the first visible chart when a chosen panel's box is missing.
- `c9de0ba` Item 4 — Send clover-terminal as the user agent to the
  exchanges. Seven build sites changed; no venue code branches on
  the string; brand-check allowlist entry removed; live catalog
  data confirmed from many venues after the rebuild.
- `29a0fc9` Item 2 — Clamp the funding and OI heat scale to the
  2nd-98th percentile. The legend shows the clamp and the word
  clamped; three new unit tests pass.
- `2fc2cec` Item 1 — Append pasted symbols in the correlation panel.
  Pasting merges into the list, deduplicated, capped at 50.
- Item 3 was first judged already fixed; a proper re-test (two
  visible charts, native File menu, opened file) then found one
  remaining mismatch case, fixed in `03ccc50` (see below).
- `b9a526b` Record final verification results in HANDOFF.
- Audit feature C (that batch) — Correlation matrix panel; see
  FEATURES.md row C. Live-tested: 5-symbol 1h grid matched an
  independent hand calculation on all six checked pairs, a
  10-symbol 1d load finished in about 12-16 s, a bogus symbol showed
  the "Could not load" note with a dash row, and Cancel kept the
  last finished grid. Frost `correlation()` cross-check could not be
  completed (its keep stays empty on the ETH chart at windows
  10/100/500; probe plots of the other market did render) - see the
  row's limits. Test panels removed afterwards.
- Audit feature B (this batch) — Script and drawing library; see
  FEATURES.md row B. Live-tested: export, tag, delete and re-import
  round-trips for a Frost Script and a drawing; damaged, deny-named
  and key-like files rejected with toasts; benign extra fields
  ignored; test items deleted afterwards.
- Audit feature A — Funding / OI heat mode; see
  FEATURES.md row A. Live-tested on the ETHUSDT 1h chart: legend and
  hover readouts checked against the raw `/api/funding` and
  `/api/open-interest` numbers (see the row for the figures); Book
  mode verified back after switching. The test workspace settings
  were written to the server workspace copy and restored after.
- `fc706ce` Step 0 — live numbers in `docs/AUDIT-DATA.md` (0 tracked
  markets; funding 30 days; OI hourly files to 2025-12; `/api/history`
  empty) and `/api/community` confirmed local-only in
  `docs/NETWORK.md`.
- Feature 9 (this batch) — Journal analytics tab; see FEATURES.md row 9.
  Four sample trades were checked by hand against the screen (win rate,
  profit factor, expectancy, best day, hour/weekday/symbol rows), then
  deleted; the journal reads empty after.
- Feature 8 — File → chart screenshot export; see FEATURES.md row 8.
  Copy and Save were both live-tested (2218×896 PNGs opened and checked
  as displayed); test PNG deleted afterwards.
- Feature 7 — App Nap guard + wake/network reconnect; see FEATURES.md row 7.
- Feature 6 — launch at login; see FEATURES.md row 6.
  On/off read back live (checkbox, defaults mirror, sfltool
  [enabled/disabled]); a real log out/log in was not tested, a
  hidden test launch (open --hide) was used instead.
- `a85077e` Update feature docs after the hotkey review fix
- `4a2205e` Review fix — quit while hidden by the hotkey; modifier
  storage unified on NSEvent flags (one Carbon conversion at registration)
- `bdb01dd` Feature 5 — global hotkey (Carbon, Control+Option+C)
- `0878183` Feature 4 — Sparkle auto-update + signed appcast
- `8c503cd` Feature 3 — Keychain storage for server secrets
- `baf159e` Feature 2 — Dock badge + menu bar item
- `894917b` Feature 1 — native notifications for alerts
- `5e1c784` and earlier — brand fixes, build-time brand guard, catalogs

Detail per feature, including what was and was not tested, is in
`docs/FEATURES.md`. Release/update mechanics are in `docs/RELEASING.md`;
outbound connections in `docs/NETWORK.md`.

## Final verification (2026-12-14)

Clean universal build from HEAD `1e1cd15` (`./macos/build.sh`, exit 0;
the app binary reports `Mach-O universal binary with 2 architectures:
[x86_64] [arm64]`). `python3 macos/brand-check.py
"dist/macos/Clover Terminal.app"` printed its allowed-internal-names
list, then `Allowed credit lines: 6` and
`passed: 3 binaries, the web pages and Info.plist hold no old name`
(exit 0).

Git-history secret scan (all revisions, not only current files):
grepped for API-key/token/password/private-key signatures, `.env`
and key filenames, personal paths and emails. No real secret was
found: only `.env.example` placeholders (`change-me`, empty token
values), the Sparkle `sign_update` tool path in build docs, an
`ssh-keygen -t ed25519` example in the README, and the upstream
Sparkle license copyright line. No tracked `.env`, private key,
PostgreSQL data or personal path/email. `.gitignore` excludes
`/dist/`, `/target`, web build output and wasm package dirs,
vendor pgsql/Sparkle/bin trees, `/shots/`, `.env*` (except
`.env.example`), `/data`, `tradoor-backup*.sql` and `*.log`.

Smoke tests in the running app, each worked unless noted:

- Funding heat mode: worked. Legend read
  `Funding -0.0055%/8h 0 +0.0055%/8h`.
- OI heat mode: worked. Legend read
  `Open interest -248.17% 0 +248.17%`. Heat was then turned off and
  the chart setting restored.
- Script/drawing library: worked. A test script exported with
  exactly the fields `[about, app, exportedAt, format, name,
  source, tags, version]` (`app=clover-terminal`,
  `format=frost-script`, `version=1`); delete removed it from the
  server list; import of the exported file opened it in the editor
  only, with the "nothing is saved or run until you save it" toast
  and the server list still empty.
- Correlation matrix (5 symbols, 1h, lookback 500): worked. The grid
  matched the earlier hand calculation (BTC×ETH 0.88, ETH×SOL 0.90,
  XRP×DOGE 0.88, and so on). The test panel was removed afterwards.
- Journal analytics tab: worked (empty state). With no trades on
  this install the tab shows "No trades yet"; the numbers were
  hand-checked in the feature pass and are not re-checked here.
- Chart screenshot Save: worked (Shift+click produced a 403,122-byte
  `image/png` blob with no error toast). Copy: worked (plain click
  showed "Chart copied" and the clipboard held an `image/png` item).
- Menu bar item: worked. The clover status item is on screen with
  the setting `clover.showMenuBarItem = 1` (default on).
- Global hotkey (Control+Option+C): worked in the show direction —
  from the Finder it brought Clover to the front. The hide direction
  could not be confirmed with synthetic key events, which do not
  reach the Carbon hotkey reliably; last hand test on a real
  keyboard (Control+Option+G) hide/show from another app worked.
- Quit: worked. `quit app` ended the app; no app, server, recorder
  or Postgres processes remained and the health endpoint stopped
  answering.

Known issue, now fixed: the correlation panel's "Add symbol" box
replaced the whole symbol list when pasted text contained a space,
comma or semicolon. Item 1 below fixes it.

## Four small items (2026-12-14, after final verification)

1. Correlation paste (`2fc2cec`): `setSymbolsFromText` now merges
   pasted symbols into the existing list, deduplicated against the
   list and within the paste, capped at 50, with a toast for what
   was skipped. Live-tested in the rebuilt app: the default five
   plus a pasted `BNBUSDT, ADAUSDT` gave 7 chips; a 55-symbol paste
   stopped at 50 with the "At most 50 symbols" note. Test symbols
   were removed by hand afterwards; the five defaults persist.
2. Heat scale (`29a0fc9`): the shade end was the largest absolute
   value in view, so one recorder-gap spike (±248.17% on OI) made
   ordinary bars pale. The end is now the larger magnitude of the
   2nd and 98th percentiles of the signed values in view (largest
   value below 20 points); the legend shows ±clamp plus "clamped".
   Before: OI legend ±248.48%, wide pale bands. After: legend
   ±0.79% clamped, strong bands. Screenshots were taken before and
   after in the running app.
3. Screenshot name/picture: first pass said already fixed (in-page
   capture at 4h and the native in-page answer matched). Proper
   re-test on 2026-12-14: two visible charts, ETHUSDT 1h left and
   ANTUSDT 4h right, different symbol and timeframe. The right
   chart was focused (real mouse click on its body), then File →
   Save Chart Image… in the native window; the panel defaulted to
   `clover ANTUSDT 4h 2026-12-14 23-20.png` and Save was pressed
   with no name edit. The saved file opened and its title reads
   `ANTUSDT 4h · Binance Perp` — name and picture match. Code read
   then found a remaining case in `chartRect` (`native-chart.ts`):
   when a panel was chosen but its box was missing (behind a tab
   or maximized group, a parked desktop, or a stale id), it fell
   back to the first visible chart while the name still came from
   the chosen panel. Fixed in `03ccc50`: a chosen panel with no
   box now returns no rect, so the shell reports no chart to save;
   the first-visible fallback remains only when no panel was
   chosen, where name and picture agree. Rebuilt (exit 0, brand
   check passed) and re-tested the native save: panel defaulted
   to `clover ANTUSDT 4h 2026-12-14 23-24.png`, the file's title
   reads `ANTUSDT 4h · Binance Perp`.
4. User agent (`c9de0ba`): the string was built at seven sites
   (`concat!("tradoor/", env!("CARGO_PKG_VERSION"))`) in
   `bins/server/src/{catalog,footprint_history,indices,liq_map,
   relay,open_interest}.rs` and `crates/ingest/src/lib.rs`. No venue
   code branches on it: `crates/venues` never reads a user agent,
   and the server only stores the browser's own user agent at
   sign-in (`local.rs`, `discord.rs`, `account.rs`). All seven now
   read `clover-terminal/<version>`, each file marked "MODIFIED by
   Clover Terminal (Item 4)", and the `tradoor/<version>` allowlist
   entry is removed from `macos/brand-check.py`. After the rebuild
   the binaries hold `clover-terminal/0.14.1` and live catalog data
   arrived from 42 venues (e.g. aster-perp, binance-perp, bingx-perp
   BTCUSDT prices).

Final rebuild from HEAD `03ccc50`: `./macos/build.sh` exit 0,
universal binary, brand-check exit 0 (`passed: 3 binaries, the web
pages and Info.plist hold no old name`, no user-agent line left).
Nothing is pushed.

## Funding and open interest alerts (2026-12-15)

Built in `384ccd9`, guarded in `cb5f600`. Live-tested in the
running app (new build, Browser preview): the API funding alert
just below the latest recorded rate fired with a `metric: funding`
log line, the open interest control stayed active, and the panel's
"ETH Funding Greater Than 0.05 %/8h" stayed Active after 30
seconds. The first panel run (before the guard) fired that far
alert at the ETH price; the probe then got HTTP 400 with no log
line. Server tests: 243 passed. Web tests: 406 passed. Rebuild
from HEAD `cb5f600`: exit 0, brand-check exit 0. Test alerts
deleted. Nothing is pushed.

## Layout fix and optimisation (2026-12-15)

The recommended layouts looked broken: DOM & Tape saved its
layout but the DOM and tape panels stayed blank, and their tabs
never loaded. Cause: a page left open across a rebuild asks for
chunks that were replaced; the server answered those missing
`/assets/...js` files with the index page (200, `text/html`), so
the import hung or failed quietly and showed nothing; a hung
chunk import never timed out at all. A fresh tab on the new build
always worked.

- Layout fix (`902953a`): a lazy import now fails after 15 s into
  the Reload box (`lib/lazy.tsx`), and the server answers 404 for
  a missing `/assets` file (`bins/server/src/api.rs`), so a stale
  page fails fast and its Reload button loads the current build.
- Optimisation (`a4a47f6`): hidden tabs asked the server every 30
  s (alerts), 60 s (signals, health) and 30 s (workspace), and a
  stalled read could hold a connection for minutes. The alerts,
  signals and health polls now run only while the tab is on
  screen and catch up when it shows; `everyVisible` runs at once,
  so the liquidations panel no longer loads twice. Web tests: 406
  passed.

Rebuilt from HEAD `a4a47f6`: exit 0, brand check passed. Live on
the new build (index-xF6YWmo6.js): missing and old chunks answer
404, a real file 200; all four recommended layouts render —
Classic, Multi-timeframe, Order flow (footprint fetched 200 and
drawn; the old 12 s hang was the same stale-tab stall, the
endpoint itself answers in 2 ms) and DOM & Tape (DOM canvas and
tape rows). The footprint endpoint was checked directly: 200 in
0.002 s. Nothing is pushed.

## Layouts menu in the built app (2026-12-15)

A later report said the Layouts tab in the built macOS app did
not work: the menu opened, but a click in it did nothing. The
same web build worked in a normal browser, so the page logic was
not the cause. The cause was the native shell: it answered none
of the page's dialog, file-choice or download asks, so every
click that needed one stalled with no visible effect.

- Native handlers (`ebd7e28`): `macos/Sources/AppDelegate.swift`
  now answers the page's confirm, prompt and alert asks with
  macOS boxes, opens a macOS open panel for file inputs (JSON
  only, as the pages accept), and writes downloads through a
  save panel (`WKDownloadDelegate`: the page's file name,
  Downloads folder, macOS asks before overwrite).
- Download policy (`41ff612`): the first handler commit still
  cancelled blob downloads. The navigation policy now answers
  `.download` when the action should perform a download, so
  Export JSON files (layout, Frost Script, drawing) reach the
  save panel instead of vanishing.
- Rebuilt after both commits; brand check passed; health
  `{"db":true,"local":true,"ok":true}`.

Live in the native app, through the real UI:

- All four recommended layouts (Classic, Multi-timeframe, Order
  flow, DOM & Tape): each showed its confirm box and applied on
  OK.
- Export JSON: the save panel opened ("Save As:
  clover-dom-tape", Downloads) and `~/Downloads/clover-dom-tape.json`
  (10,672 bytes, name "DOM & Tape", root `split`) landed on disk.
- Import JSON: the macOS open panel opened; an edited copy
  (name "Imported Layout Test") was chosen, confirmed
  ("Open Imported Layout Test? The layout in use is replaced…")
  and applied. The file differs from the export only by `name`,
  so the change came from the real file.
- Save the layout in use: the native prompt "Save this layout
  as" answered, the save completed (toast seen), and the Saved
  list showed "Imported Layout Test — saved 2026-12-15 02:14".
  The exact typed name was not confirmed (automation typed into
  the command palette instead), so treat the name as unverified.
- Saved load: clicking the saved row showed "Open Imported Layout
  Test? …", and OK applied it and closed the menu. Delete (the
  × button) was not reached: no synthetic click on the row's
  right end produced the delete confirm, so delete stays
  unverified. There is no rename UI for saved layouts.
- Number tabs 1-4 and "+": each click lit the right tab (the
  green run moved to the clicked tab), and "+" made a lit 5th
  tab. The 5th test desktop was not closed (its right-click
  menu never opened under automation); it is a leftover empty
  desktop. Right-click on a tab is expected to show Rename /
  Close desktop, but that menu was not seen live.
- Library (Frost Script/drawing): Import file opened the real
  macOS panel (JSON only); `clover-script-finaltest.json`
  (edited to name "ImportDialogTest", source
  `plot(volume, "V")`) opened the editor seeded unsaved with
  exactly that name and source; Save stored it (the Library
  then listed "ImportDialogTest"). Export opened the save
  panel ("Save As: clover-script-importdialogtest",
  Downloads) and wrote a real file with fields `{app, format,
  version, name, source, about, tags, exportedAt}`. Drawing
  export/import were not re-run live; they use the same blob
  download and file input, so the same handlers cover them.

Honest note on earlier Library tests: the Dec 14 files
`clover-script-finaltest.json` and `clover-drawing-libtpo.json`
in Downloads cannot have come through a real native file
dialog, because none existed then. Those earlier tests fed
exported text through the page's own input in a browser
preview; only the tests above went through the real macOS
dialogs. No web-view console is available in the native app
(no `WKWebView` console log under `~/Library/Logs/Clover/`);
the browser console showed only the expected local-sign-in
401s. Nothing is pushed.

## Page dialogs, files, links and clear buttons in the native app (2026-12-15)

The Layouts bug was one case of a class: the page asks for
something the native shell must answer. Every ask in
`web/` was searched and checked against `AppDelegate.swift`.

| Ask in the page | Where | Native shell |
| --- | --- | --- |
| `confirm` / `prompt` / `alert` | LayoutsMenu, Library, AlertsPanel (delete all, clear log), App.tsx and Settings (reset workspace, switch id), Account (sign out, keep, unlink), FlowPanel, LayoutPicker, Settings Advanced (footprints, candle history) | NSAlert boxes (`ebd7e28`). Answered. |
| `<input type="file">` | LayoutsMenu and Library, JSON only | NSOpenPanel, `.json` only (`ebd7e28`). Answered. |
| blob / anchor downloads | LayoutsMenu export, Library download (script, drawing), StrategyTester CSV, PnlCard PNG | WKDownloadDelegate, save panel, `.download` policy (`ebd7e28`, `41ff612`). Answered. |
| `window.open('', '_blank')` | Account (Telegram/Discord sign-in), Settings (Discord connect) | `createWebViewWith` answers null for about:blank, so the page's own fallback `location.href = url` runs and the policy sends it to the browser. |
| `target="_blank"` links | Help (Hugging Face), AnnouncementBar, IndicatorPicker and FormulaEditor (`/community.html`, `/doc.html`), BacktestSetup (`/doc.html#strategies`), Account and Settings (Telegram), AccountsView (venue API page) | External links went to the browser. Local pages were loaded into the app's own web view, replacing the app (no Back button). Fixed in `16a7405`: local pages go to the default browser too. |
| `navigator.clipboard` | FormulaEditor (writeText), StrategyTester, community page share, Settings browser id, ChartPanel copy, capture.ts and PnlCard image write | WKWebView supports writeText. Answered. Image write not tested. |
| `beforeunload` | `lib/rule-watch.ts` (warning when page-only alerts would stop) | WKWebView does not run beforeunload handlers and has no delegate ask for it. Not handled; no fix. |
| print dialogs | none in the web code | — |
| drag and drop of files | none; only panel moving (`workspace/Layout.tsx`) | — |

### Tested live, real UI (build `16a7405`)

- Journal trade: added by hand (BTCUSDT long 44,000 / 43,000 /
  46,000), History, opened it, Delete then Delete for good:
  removed; `journal_trade` 0 rows.
- Alert: created (BTCUSDT crossing 44,318.2), it triggered; More →
  Delete all alerts showed "Delete all 1 alerts?" and OK removed
  it (0 rows); More → Clear log showed "Clear 3 log entries?"
  and OK emptied `alert_log`.
- Drawing: trendline drawn on BTCUSDT 1h, Library → Delete
  showed "Delete trendline · 2026-12-15 14:19?" and OK removed
  it (0 rows).
- Saved layout: "+ Save the layout in use" → prompt, typed
  "DeleteLayoutTest" (now verified to type), Enter → toast
  "Saved DeleteLayoutTest"; × showed "Delete DeleteLayoutTest?
  The layout in use stays as it is." and OK left the Saved
  list at "None yet".
- Settings → Advanced: Reset workspace showed "Replace this
  workspace with the default layout?" and OK loaded the default
  layout; General → Delete all footprints showed its confirm and
  the card read "nothing · 0 markets" (was 105 KB · 2 markets);
  Delete all candle history showed its confirm and read
  "nothing · 0 markets" (was 74.4 MB · 8 markets).
- External links: BacktestSetup "Strategy words ↗", the
  IndicatorPicker community showcase link, the Frost Script
  "the full reference ↗" and Help's Hydromancer Reservoir link
  each opened the right URL in Firefox (the default browser) in
  a new tab, and the app stayed intact behind it. The first three
  are the local pages fixed in `16a7405`.
- Clipboard: Frost Script "Pine Script → Frost: copy AI
  instructions" showed "Copied the instructions for an AI" and
  `pbpaste` held 21,125 bytes starting "INSTRUCTIONS FOR AN AI:
  CONVERT A PINE SCRIPT v6…".
- Could not test: the Announcement "Read more" link (no
  announcement set), Telegram/Discord connect links (no bot keys
  on this server), the AccountsView exchange API link (no venue
  connected), the Settings browser-id Copy button (this browser
  is signed in, so the row is hidden), and clipboard image
  writes.

Cleanup: all test rows removed (drawing, alert, alert_log,
journal_trade 0; workspace saved layouts empty), no files in
Downloads, the four Firefox tabs the link tests opened were
closed. The clipboard now holds the copied AI instructions
(the previous contents could not be restored).

## Build

```sh
./macos/build.sh
```

Builds the universal (arm64 + x86_64) app, DMG, `dist/updates/` zip and
signed `dist/updates/appcast.xml`; runs the brand check. `sign_update`
reads the EdDSA private key from the login Keychain and may show a
Keychain prompt during the build — allow it, or the build waits.

## Open items

1. **GitHub repo URL not given yet.** When it arrives: put it in
   `macos/SOURCE.txt`, the About panel, the Source Code menu item and the
   four learn pages' source link; set `SUFeedURL` in `macos/Info.plist`
   (the one config value) to the GitHub Pages/Releases appcast URL;
   rebuild. Sparkle installs cannot be proven until then.
2. **Developer ID.** Builds are ad-hoc signed. A completed Sparkle
   install-over, notarization, and no Keychain re-prompt after rebuilds
   all need a "Developer ID Application" certificate (`CODESIGN_IDENTITY`).
   The fake-feed Sparkle test verified EdDSA and refused the install on
   a cdhash mismatch after re-signing the test copy — expected with
   ad-hoc; see `docs/RELEASING.md`.
3. **EdDSA private key backup.** The Sparkle private key exists only in
   the login Keychain (item made by `generate_keys`, account
   `https://sparkle-project.org`). Export/back it up (Keychain Access).
   If lost, existing installs cannot take signed updates. The public key
   is `SUPublicEDKey` in `macos/Info.plist`.
4. **Feature 5 checks still open:** another-Space use (this Mac has
   one Space only; synthetic Control+Right did not switch) and the
   registration-conflict dialog (Carbon accepted a duplicate
   Command+Shift+9 silently in the test; the dialog path needs a
   registration the system refuses, status -9878 seen in isolation).
   Quit while hidden **is** fixed and live-tested (`4a2205e`); the
   recorder **is** hand-tested on a real keyboard now
   (Control+Option+G, shown as `⌃⌥G`, hide/show from another app).
   Later retest also passed: an outside quit request while hidden
   (after the deferred ask was cancelled, and also right after
   hiding) ended the app and stopped the server. A further retest
   found the early case: a quit 1.5s after hiding was cancelled by
   the timing rule and the app ended ~3s later on the automatic ask
   (system log). Fixed by declaring automatic termination in
   Info.plist so no automatic ask follows a hide; the 1.5s quit then
   ended the app and stopped the server at once, and the hidden app
   stayed up through 9s with no automatic ask in the log.
   Retest after this fix also passed: a legacy Carbon-bits value was
   converted on read, the hidden app stayed alive past the old ~3s
   deferred end, and Cmd+Q while hidden and quit while visible both
   stopped the server and ended the app.
5. **Not tested:** native Intel window start (server slice only);
   notification permission-denied path; Telegram/Discord link pages
   (need bot keys on the server); layer-8 alert-window screen capture.
6. **Test leftovers:** none intended. The correlation live test's
   panels and the CorrCheck Frost script/study were removed; the
   server workspace reads alerts, chart x2, flow, liquidations,
   signals, values, watchlist. Hotkey prefs hold the user's
   hand-recorded Control+Option+G (left as set); the dummy Keychain
   secret and test alerts were deleted. `dist/` and `shots/` are
   git-ignored build/screenshot output. The final verification pass
   left one note: the correlation test panel removed during that
   pass may reappear for one load from the in-memory workspace
   before the store re-saves; its removal is already written.
7. **Untested or unresolved:**
   - The second macOS Space (this Mac has one Space only).
   - A real logout and login (a hidden test launch was used instead).
   - A real sleep and wake cycle.
   - The archive-first correlation path (this install has no
     tracked markets or local candle archive, so it cannot be
     exercised here).
   - Frost `correlation()` showing "—" on the ETH chart at windows
     10/100/500 while other-market probes render; unresolved and
     pre-existing.
   - The GitHub repo URL (item 1) and the Sparkle key backup
     (item 3) are still needed before this repo goes public.
   - The Apple Developer ID decision (item 2) is still open.

## Rules that still hold

- Never show the old product name/logo/domain to users;
  `macos/brand-check.py` must pass (it does, in `build.sh`).
- New code in new files under `macos/`; edited Tradoor files carry the
  "MODIFIED by Clover Terminal" header. New files get the AGPL-3.0 header.
- Never edit an existing database migration; add a new one if needed.
- Secrets never in logs, git, the web bundle or plain files.
- Keep the app universal and the DMG build working.

## Clover Terminal five-feature batch (2026-12-15) — continuation notes

State: audit committed (`9d6b2df`). Features 1–5 code is in the tree (commits per feature; shared integration files in a follow-up commit). Web build passes (`cd web && deno task build`), server compiles (`cargo check -p tradoor-server`), backup unit tests pass (2), tax/portfolio tests pass (6), universal `./macos/build.sh` succeeds and `brand-check.py` passes. **No live UI testing was done for these features** — treat everything below as unverified in the running app.

### What is done / missing
- Feature 1: server backup module (`bins/server/src/backup.rs`), migration V66 (`app_setting`), routes `/api/backups*`, daily scheduler, Settings → Backups, File menu items, `cloverOpenBackups` event, Reset workspace pre-snapshot. Missing: pre-delete hooks for every other destructive button (Delete all footprints, Delete all candle history, Delete all alerts/log, clear drawings, layout import, update), quit-time snapshot, "restore from file" native open panel filter `.cloverbackup` (uses generic JSON filter in web input only), Show-in-Finder uses hardcoded `~/Library/Application Support/tradoor/Backups`.
- Feature 2: connectivity.ts, NWPathMonitor event, fullScreenPrimary, small-window Settings CSS, offline footer/toast, chart OFFLINE badge. Untested live.
- Feature 3: `clover://` URL scheme, AppDelegate `cloverNative` handler, `waitForServer` on `/api/health`, `shortcuts.ts` validation and existing alert path. Untested live. Phrases to try: `clover://price/ETHUSDT`, `clover://alert?symbol=ETHUSDT&price=3000&dir=above`. Spotlight/Shortcuts app indexing not available because App Intents metadata could not be built.
- Feature 4: calendar opt-in + UA + local events/import done. Missing: funding settlement markers on chart, `/api/funding` timeline, on-chart calendar markers (engine has no marker API; would need Rust/WASM chart changes). Also verify `load_enabled` and new routes on a running server; `/api/econ/settings` requires session auth.
- Feature 5: portfolio panel + tax export + tests done. Not live-tested.

### Tax test ledger hand calculation (in `web/src/lib/tax.test.ts`)
Close dates decide the year (UTC). Fees of each trade split over its closes by quantity.
- T1 BTC long 2025-12-20→2026-01-10, qty 1, 40000→42000, fee 100 → proceeds 42000, basis 40000, fee 100, gain 1900 (2026).
- T2 BTC long 2026-02-01→03-01, qty 2, 45000→40000, fee 90 → proceeds 80000, basis 90000, fee 90, gain -10090.
- T3 BTC long 2026-04-01→04-21, qty 3, 50000, fee 150; partial close 1 @ 55000 on 04-11 (basis 50000, fee 50, gain 4950); close 2 @ 48000 on 04-21 (basis 100000, fee 100, gain -4100) → FIFO 2026: proceeds 355400, basis 358400, fees 398, gain -3398.
- T4 ETH long 2026-05-01→05-15, qty 4, 2000→2500, fee 20 → gain 1980.
- T5 ETH short 2026-06-01→06-11, qty 2, 3000→2500, fee 15 → gain 985.
- T6 BTC long 2026-02-15→03-10, qty 1, 60000→61000, fee 10 → FIFO gain 990.
- T7 SOL long 2026-08-01→08-11, qty 10, 100→120, fee 5 → gain 195.
- T8 ETH long 2026-09-01→09-21, qty 2, 2200→2100, fee 8 → gain -208.
- LIFO: 03-01 BTC closes match the newest opens first: T6 (basis 60000, fee 45, gain -20045) then T2 (basis 45000, fee 45, gain -5045). T6 on 03-10 is its own lot (basis 61000, fee 10, gain 990, as in FIFO); total gain still -3398.
- Average cost: 03-01 BTC closes use the average of open cost (basis 100000, fee 90, gain -20090); T6 on 03-10 is its own lot (gain 990); totals still -3398.
- Paper P1 SOL 2026-10-01→10-05 excluded by default. 2025 and 2027 have no closes (empty years).

### How to test by hand (read-only API keys)
Create a read-only Hyperliquid API key/agent (no trade permission) in the Trade panel; open Layouts/Commands → Portfolio panel; verify balances/positions match the exchange UI and the "not connected" note for other venues. Tax export: Journal → Tax export, choose year and method, download CSV and printable summary; compare a few rows with exchange fill history.

### Next steps
1. Live test on a throwaway data folder (app currently hardwired to `~/Library/Application Support/tradoor`; add an env override or clone the app before testing).
2. Add pre-delete snapshot calls to remaining destructive buttons and layout import/update.
3. Add funding/calendar chart markers (engine/WASM) or document clearly as not implemented.
4. Split shared integration edits into clean per-feature commits if required; run brand-check output capture and final smoke tests (Layouts menu, hotkey, notifications, correlation, library, quit).

## Second pass (2026-12-15)
- Feature 4 chart markers implemented (see docs/FEATURES.md). Live test found and fixed three issues: colour strings had to be hex for the engine, funding fetch used wrong `readHeat()`/`isLight()` call signatures, marker anchor price must be inside the view (uses last price). Funding markers now show in the running app (screenshot in docs/screenshots/qa).
- Feature 1: restore SQL fixed (`$1::text::json`) after live API test failed; rebuild and live retest needed. All pre-delete hooks + native quit/update snapshots added. Backup local endpoint is open-without-session but only accepts loopback requests with loopback Origin/Host and local mode.
- Item 5: removed tradoorterminal API comparison + TRADOOR_HISTORY_KEY (now CLOVER_HISTORY_KEY for manual Coinalyze import); brand-check hostname rule added; DoH setting added.
- Still not live-tested: Feature 2 offline/fullscreen/resize; Feature 3 clover:// open/closed; Feature 5 Portfolio/Tax UI; Feature 4 manual add and .ics/.csv import + failure state; Feature 1 Settings Backups UI, wipe/restore counts, solve restore retest; earlier smoke tests. `docs/QA-REPORT.md` lists every unrun item.
- Test helpers: launch test app with `CLOVER_DATA_DIR=/tmp/clover-qa-data CLOVER_EPHEMERAL_WEB=1 "<app>/Contents/MacOS/Clover"` through a persistent process runner (a plain `&` dies with the shell). Throwaway DB psql port was 8001 and server 8000 while the real app ran on 5438/8080.

## Third pass (2026-12-15, latest)
- Backup restore fixed and verified live through Settings → Backups (three bugs: `$1::json` cast, sequence sync on tables without `id`, and the dump reading `json_agg` as text — after this fix backups contain real rows; before, every backup held 0 rows for all 15 tables). “Show in Finder” fixed for the `CLOVER_DATA_DIR` override and the `data/Backups` path.
- Funding chart labels thin out when zoomed out (commit `6c11e25`); About/Source placeholders added with `macos/release-check.py` + `CLOVER_RELEASE=1` build gate (commit `5c88b38`).
- Live results, exact texts and numbers: see `docs/QA-REPORT.md` top section. Still could not test: file-picker selection by automation (restore-from-file and `.ics` import — both proven at API/manual level), full-screen and window resize (no visible effect via automation), global-hotkey hide/show (no visible change observed), app-closed `clover://` launch, delete-all-triggered and delete-all-footprints buttons (not reachable with the seeded data), DoH toggle live flip.
- Test instance (throwaway `/tmp/clover-qa-4`) was quit cleanly at the end of this pass; no quit snapshot was created because one already existed today. The user’s real app and data folder were not touched.

## Hand tests — steps you do by hand (needs hand test)

Automation cannot do these steps. Each item below is marked **needs hand test**.
Do them in this order. Start the app normally (open `Clover Terminal.app`).
No test folder is needed for these steps; they use the normal behaviour.

### 1. Native file picker — Restore from file (needs hand test)
1. Open the app. Go to **Settings → Backups**.
2. Click **Back up now**. A new snapshot name appears in the list.
3. In Finder, open the Backups folder (click **Show in Finder**). Copy the new
   `.cloverbackup` file to the Desktop.
4. Back in Settings → Backups, click **Restore from file…**.
5. In the file picker, click the copied file on the Desktop **once** so it is
   highlighted, then click **Open**.
6. You must see restore run. The snapshot named in step 2 is restored, and a
   new `before-restore` snapshot is made first. Check the row counts in the
   Backups list match what they were.
7. Damaged file: make a text file with the word `not a backup`. Rename it so
   it ends in `.cloverbackup`. Choose it with the same steps. The app must
   refuse it and show a damaged-file message. No counts change.

### 2. Native file picker — Calendar import (needs hand test)
1. Open the app. Open the **US Economic Calendar** panel (Commands → calendar).
2. Make a small file on the Desktop: `test.ics` with one event:
   line 1 `BEGIN:VCALENDAR`, line 2 `BEGIN:VEVENT`, line 3 `SUMMARY:QA Event`,
   line 4 `UID:qa1`, line 5 `DTSTART:20261220T120000Z`, line 6 `END:VEVENT`,
   line 7 `END:VCALENDAR`.
3. In the panel click **Import .ics or .csv**. Click `test.ics` once, then **Open**.
4. The event `QA Event` must appear in **My events**.
5. Empty file: make `empty.ics` with no text. Import it the same way. The app
   must say nothing was added, and no event appears.
6. Damaged file: make `bad.ics` with the word `hello`. Import it the same way.
   The app must refuse it with an error. No event appears.

### 3. Full screen (needs hand test)
1. Open the app, windowed, not full screen.
2. Press **Control + Command + F**.
3. The window must fill the screen. The menu bar hides. Move the mouse to the
   top: the menu bar appears.
4. Press **Control + Command + F** again. The window must return to its old
   size and place.
5. Note down: did steps 3 and 4 work? Did the chart redraw correctly after?

### 4. Small and large window (needs hand test)
1. Open the app.
2. Drag the window corner to a small size (about 720 × 480, the smallest allowed).
3. Check: top bar, Settings sidebar, and chart labels stay readable. No text
   overlaps.
4. Drag the window large (fill the screen, still windowed).
5. Check the same things. Note down anything that overlaps or is cut off.

### 5. Global hotkey (needs hand test)
1. Open the app so its window is shown.
2. Press **Control + Option + C**. The window must hide.
3. Press **Control + Option + C** again. The window must come back, in front.
4. Open Settings → General, find the hotkey setting. Change it to another key
   set (for example Control + Option + V). Click where the setting saves.
5. Press the new keys: the window hides. Press them again: it returns.
6. Press the old keys (Control + Option + C): nothing must happen.
7. Change the hotkey back to Control + Option + C.

### 6. Stage Manager (needs hand test)
1. Turn Stage Manager on: System Settings → Desktop & Dock → Stage Manager on.
2. Open the app. Click another app so Clover goes to the side thumbnails.
3. Click the Clover thumbnail. The window must come back at the same size.
4. Open a second app window beside it. Check Clover is not cut off.
5. Turn Stage Manager off again.

### 7. Sleep and wake (needs hand test)
1. Open the app and let the chart go LIVE.
2. Close the laptop lid (or Apple menu → Sleep) for one minute.
3. Open the lid. Wake the Mac.
4. Within about ten seconds the footer must show `• 1 online` again and the
   chart must say `LIVE`. Note down any error message you see.

### 8. Delete all footprints (needs hand test)
1. Open the app. Open a chart. Change the chart type to **Footprint**.
2. Leave the chart open for at least two minutes so the recorder writes data.
3. Open **Settings → General**. Under **Footprints in this browser** →
   **Stored here**, the card must no longer read `nothing · 0 markets`, and a
   **Delete all** button must be there.
4. Click **Delete all**. Read the confirm text. It must say a backup is saved first.
5. Click OK. Two things must happen: a new `before-delete-footprints` snapshot
   appears in the Backups folder, and **Stored here** reads `nothing · 0 markets` again.
