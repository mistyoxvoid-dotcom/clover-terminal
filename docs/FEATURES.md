<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Clover Terminal — native macOS features

Five features were added to the macOS shell, in this order, one commit each.
Nothing else was changed in the web app or the Rust server except where a
feature could not work without it.

| # | Feature | Status | How it was tested | Known limits |
|---|---------|--------|-------------------|--------------|
| 1 | Native notifications for triggered alerts (UserNotifications, permission asked when the user makes an alert) | Working | Live in the running app: permission prompt allowed, test notification seen, a real server-fired ETHUSDT alert produced a native banner, clicking it brought the window to the Log, restart re-sent nothing. | The permission-denied path is code-only, not live-tested. |
| 2 | Dock badge (unseen triggered alerts) + menu bar item (template clover icon, Show/Hide, unseen count, Server Running/Stopped, Open Alerts, Preferences, Quit; optional focused-chart price, off by default; hide item and keep-running preferences) | Working | Live: real server alerts raised the unseen count to 1; the menu was seen (Hide, count, "Server: Running", Open Alerts); Open Alerts cleared the count; keep-running ON left app + server alive after closing the window, OFF quit both. | Menu-bar price was seen on (`ETHUSDT.P 1,475.33 ▲`); it is shell-polled, so it can lag a few seconds behind the chart. |
| 3 | Server secrets in the login Keychain (Telegram/Discord/admin/local-password/history), Supervisor passes them as env vars at launch; Preferences add/replace/delete showing only Set/Not set | Working | Live: a dummy Telegram token saved through Preferences flipped the row to Set and was found in the login Keychain; Delete removed it (row back to Not set, item gone); seeded Keychain value reached the server env on relaunch; a plain launch-env value won and migrated by name (names only in the log). Test secret deleted afterwards. | No plain secret files existed to migrate (`.env.example` holds names only). Launch-env value still wins over Keychain (developer use). Ad-hoc signing may re-prompt for Keychain access after a rebuild; a Developer ID signature fixes it. Trading keys stay in the web page's encrypted IndexedDB vault; the session cookie stays the server's. |
| 4 | Sparkle 2 auto-update: "Check for Updates…" menu item, Preferences automatic-checks toggle (off by default, ask on first launch), EdDSA-signed appcast from `build.sh` | Partly | Live menu/toggle checks seen in the app. Fake-feed test on a throwaway copy: feed-down showed Sparkle's error dialog; with the feed up, Sparkle offered version 999.0.0 ("you have 0.14.1") and verified the EdDSA signature (`OK: EdDSA signature is correct for update`). | Install did **not** complete: Sparkle refused because the test copy had been re-signed after editing its feed URL (`Code signature of the new version doesn't match the old version`, cdhash mismatch). A completed install needs same-certificate builds, i.e. a Developer ID signature. Feed URL is a placeholder (`https://example.invalid/clover-terminal/appcast.xml`) until the public repo exists. Private EdDSA key is in the login Keychain only — back it up (see `docs/RELEASING.md`). |
| 5 | System-wide show/hide hotkey via Carbon `RegisterEventHotKey` (default Control+Option+C, no Accessibility permission); Preferences record / reset / disable; conflict reporting | Working | Live in the running app: default Control+Option+C hid and showed the window with app and server alive throughout; unticking Enabled stopped the key entirely and re-ticking restored it; Reset restored Control+Option+C. After the quit-while-hidden fix (commit `4a2205e`): hide, show, then Quit (Cmd+Q) while hidden ended the app and stopped its server (checked by process and health endpoint); quit while visible also ended app and server. Conflict test: a small test program held Command+Shift+9; the app accepted the same combo too (Carbon allows two registrations and routes the key to one app) and showed `⌘⇧9` correctly after the modifier fix. In isolation the second registration fails with status -9878, which is the path that shows the conflict dialog. Hand-tested by the user on a real keyboard: recorded Control+Option+G in Preferences (field showed `⌃⌥G`) and pressing it from another app hid and showed the window. Later retest: a legacy value stored as Carbon bits (6144 = Control+Option, key 8 = C) was converted on read and hid and showed the window; the hidden app stayed alive past the old ~3s deferred end, and Cmd+Q while hidden ended app and server, as did quit while visible. External-quit retest: an outside quit request (the same request Dock Quit and Finder Quit send) while hidden ended the app and stopped the server, both right after hiding and after the 9s deferred-ask wait; Cmd+Q while hidden and quit while visible still ended app and server. | Another-Space use was **not tested**: this Mac has one Space only (`com.apple.spaces` shows a single ManagedSpaceID) and a synthetic Control+Right did not switch. The registration is system-wide by Carbon design, but no second-Space press was seen. The conflict **dialog** itself was not seen: Carbon accepted the duplicate registration silently here, so the dialog path is code-only until a registration the system refuses (status -9878) hits it. |

## Notes

- Review pass (commit `4a2205e`): quit while hidden by the hotkey now
  works (only the automatic ask during our own hide is refused);
  modifier storage is NSEvent flags with one conversion to Carbon at
  registration (the old mix could show a bare `9` with no symbols).
  Features 1–4 were read in the review; no code change was needed
  there. Small cleanups only: a dead variable in the recorder.
- Settings live in UserDefaults (Preferences → Cmd+,). Secrets never go to
  disk, logs, git, the web bundle or the database.
- `macos/brand-check.py` passes on the built app: no old product name in
  the three binaries, the web pages or Info.plist.
- The app is universal (arm64 + x86_64). The Intel server slice was
  verified earlier (`arch -x86_64` health OK); a native Intel window
  start was not tested.
- No Developer ID signature is used: builds are ad-hoc signed, so Sparkle
  installs over a downloaded copy and notarization need Developer ID.
  See `docs/RELEASING.md`.
- Outbound connections: see `docs/NETWORK.md`.
