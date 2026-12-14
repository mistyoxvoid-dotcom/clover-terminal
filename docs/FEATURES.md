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
| 5 | System-wide show/hide hotkey via Carbon `RegisterEventHotKey` (default Control+Option+C, no Accessibility permission); Preferences record / reset / disable; conflict reporting | Partly | Live: default Control+Option+C hid and showed the window with app and server alive throughout (hiding is a toggle, not a quit); unticking Enabled stopped the key entirely and re-ticking restored it; Reset restored Control+Option+C in the defaults. | Recording a **new** combination with synthetic key events did not take (the recorder stayed in recording state) — a real keyboard press into the recorder is untested. Another-Space use was not tested (the registration is system-wide, but no second Space test was done). No competing registration was available, so the conflict dialog path is code-only. |

## Notes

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
