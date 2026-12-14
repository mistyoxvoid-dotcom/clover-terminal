<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Handoff — Clover Terminal (macOS)

State at the last commit on `main`: audit feature C (correlation
matrix panel) is the newest commit below, on top of feature B
(script and drawing library), feature A (funding/OI heat mode) and
Step 0 (`fc706ce`, live audit numbers and `/api/community`
local-only confirmed). All three audit features of this batch are
built and committed, one commit each. Feature 9 (journal analytics)
is under them. Nothing is pushed.
The five native features are committed one per commit on top of the
earlier brand/profile work, with a review fix on top. Feature 5 is now
Working: the user hand-tested the recorder on a real keyboard
(Control+Option+G shown as `⌃⌥G`; hiding and showing from another
app worked). A legacy-modifier fix (shortcuts saved as Carbon bits
before the flag change still work) follows this state; its commit
is the newest one below when present.

## Commits (newest first)

- Audit feature C (this batch) — Correlation matrix panel; see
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
   git-ignored build/screenshot output.

## Rules that still hold

- Never show the old product name/logo/domain to users;
  `macos/brand-check.py` must pass (it does, in `build.sh`).
- New code in new files under `macos/`; edited Tradoor files carry the
  "MODIFIED by Clover Terminal" header. New files get the AGPL-3.0 header.
- Never edit an existing database migration; add a new one if needed.
- Secrets never in logs, git, the web bundle or plain files.
- Keep the app universal and the DMG build working.
