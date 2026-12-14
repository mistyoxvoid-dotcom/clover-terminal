<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Handoff — Clover Terminal (macOS)

State at the last commit on `main`: `4a2205e` "Fix quit while window
is hidden by the hotkey". Nothing is pushed. The five native features
are committed one per commit on top of the earlier brand/profile work,
with a review fix on top.

## Commits (newest first)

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
4. **Feature 5 checks still open:** recording a new shortcut with a real
   keyboard (synthetic events did not take; see the manual steps in
   `docs/FEATURES.md` review notes / the chat report), another-Space use
   (this Mac has one Space only; synthetic Control+Right did not switch),
   and the registration-conflict dialog (Carbon accepted a duplicate
   Command+Shift+9 silently in the test; the dialog path needs a
   registration the system refuses, status -9878 seen in isolation).
   Quit while hidden **is** fixed and live-tested (`4a2205e`).
5. **Not tested:** native Intel window start (server slice only);
   notification permission-denied path; Telegram/Discord link pages
   (need bot keys on the server); layer-8 alert-window screen capture.
6. **Test leftovers:** none intended. Hotkey prefs were reset to unset
   (default on); the dummy Keychain secret and test alerts were deleted.
   `dist/` and `shots/` are git-ignored build/screenshot output.

## Rules that still hold

- Never show the old product name/logo/domain to users;
  `macos/brand-check.py` must pass (it does, in `build.sh`).
- New code in new files under `macos/`; edited Tradoor files carry the
  "MODIFIED by Clover Terminal" header. New files get the AGPL-3.0 header.
- Never edit an existing database migration; add a new one if needed.
- Secrets never in logs, git, the web bundle or plain files.
- Keep the app universal and the DMG build working.
