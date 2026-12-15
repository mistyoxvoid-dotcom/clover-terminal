<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Releasing Clover Terminal: updates with Sparkle 2

## Placeholders to replace before shipping

**Do not ship a build while any of these placeholders remain.** The public
Clover Terminal repository URL and its Sparkle feed URL are not known yet, so
they are written as clearly marked placeholders. Replace all four places and
keep them identical:

1. **About panel and Source Code menu item** — `macos/Sources/AppDelegate.swift`,
   constant `cloverSourceCodeURL` (`https://example.invalid/clover-terminal`
   today). The About panel shows it, and App/Help → Source Code opens
   `SOURCE.txt` next to the app.
2. **Shipped SOURCE.txt** — `macos/SOURCE.txt`,
   `<CLOVER-REPO-URL-PLACEHOLDER>` (copied into
   `Contents/Resources/SOURCE.txt` by `macos/build.sh`).
3. **Sparkle feed** — `macos/Info.plist`, key `SUFeedURL`
   (`https://example.invalid/clover-terminal/appcast.xml` today).
4. **Update appcast** — `dist/updates/appcast.xml` written by `macos/build.sh`
   from `SUFeedURL`; rebuild after changing Info.plist.

`python3 macos/release-check.py "dist/macos/Clover Terminal.app"` scans the
binary's About string, `SOURCE.txt` and `Info.plist`. It exits 1 with a list
while any placeholder remains. `CLOVER_RELEASE=1 ./macos/build.sh` runs that
check at the end and stops the build if it fails. A normal local build only
prints a reminder, so development builds can still be tested.

## How the update flow works

1. `./macos/build.sh` builds the universal app and disk image as before,
   and now also writes `dist/updates/Clover Terminal-<version>.zip` (a
   zip of the signed `.app`) and `dist/updates/appcast.xml`, signed with
   the EdDSA key (`sparkle:edSignature` on the enclosure). The signature
   comes from `macos/vendor/bin/sign_update`, which reads the private key
   from your login Keychain. If no key is found the step warns and writes
   no appcast; the app and disk image still build.
2. Upload `appcast.xml` and the `.zip` to where `SUFeedURL` points
   (Info.plist). Today that URL is a clearly marked placeholder
   (`https://example.invalid/clover-terminal/appcast.xml`) — replace it,
   in `macos/Info.plist` only, with the GitHub Pages or Releases URL once
   the public repo exists, then rebuild. The app fetches over https.
3. On a user's Mac, **Check for Updates…** (app menu, or Preferences →
   Auto-Update → Check for Updates Now) asks Sparkle to fetch the feed.
   If the feed's `sparkle:version` is higher than the installed
   `CFBundleVersion`, Sparkle downloads the zip, checks the EdDSA
   signature against `SUPublicEDKey` in Info.plist, checks the app's code
   signature, and offers to install by replacing the app in place.
4. Automatic checks are off by default (ask on first launch). Preferences
   → Auto-Update → "Automatically check for updates" turns on Sparkle's
   background checks (`SUEnableAutomaticChecks` stays false in the plist;
   the preference lives in UserDefaults and is applied at launch).

## The EdDSA key pair — back it up

- **Private key:** in your **login Keychain only** (the item Sparkle's
  `generate_keys` made, account `https://sparkle-project.org`). It is
  never in git and never on disk as a file. **Back it up**: Keychain
  Access → log in → find the Sparkle item → export it somewhere safe
  (for example an encrypted archive), or copy the whole login keychain
  with your machine backup. If it is lost, no future build can be signed
  for existing installs — you would have to ship a new public key in a
  release users install by hand, once.
- **Public key:** the base64 string in `SUPublicEDKey` in
  `macos/Info.plist`. It is safe to publish; it only verifies signatures.

## Versioning

Sparkle compares `sparkle:version` in the appcast with `CFBundleVersion`.
The appcast the build writes uses the marketing version (`$VERSION` from
Cargo.toml) for both — `CFBundleShortVersionString` (display) and
`CFBundleVersion` (comparison). `macos/Info.plist` keeps the two in
step; `build.sh` refreshes `CFBundleShortVersionString` from Cargo.toml
and expects the same value in `CFBundleVersion`. Bump both together
when you bump the crate version, so a newer build is never read as older.

## Signing: what works ad-hoc, what needs Developer ID

- **Tested with ad-hoc signing** (`--sign -`, what this build does without
  `CODESIGN_IDENTITY`): on 14 Dec 2026 a local fake feed on
  127.0.0.1 with version `999.0.0` over installed `0.14.1` was fetched by
  **Check for Updates…**, Sparkle offered the update, downloaded the zip,
  and logged `OK: EdDSA signature is correct for update`. The install
  itself was **not** seen to complete: Sparkle then refused with
  `Code signature of the new version doesn't match the old version`
  (the test copy had been re-signed after changing `SUFeedURL`, so its
  cdhash differed). Do not assume an ad-hoc build installs over another
  ad-hoc build until that is seen end to end.
- **Needs a Developer ID signature:** installing over a copy that came
  from the disk image on another Mac. Sparkle requires the new build's
  code signature to use exactly the same certificate as the old build;
  a Developer ID certificate gives that stable identity, and an ad-hoc
  build downloaded elsewhere fails Gatekeeper anyway. Notarization (the
  `NOTARY_PROFILE` / Apple ID steps in `build.sh`) also needs Developer
  ID. Set `CODESIGN_IDENTITY` to a "Developer ID Application" certificate
  and the same build script signs, notarizes, and produces the update
  zip + signed appcast with no other change.

## The vendored Sparkle

Sparkle 2.10.1 (MIT) is vendored unchanged at
`macos/vendor/Sparkle.framework`, with its tools at
`macos/vendor/bin/` (`generate_keys`, `sign_update`,
`generate_appcast`). Its license text is `macos/licenses/Sparkle.txt`,
copied into the app. To upgrade: download the new release tarball from
github.com/sparkle-project/Sparkle, replace both folders, keep the same
EdDSA key pair (do not regenerate — existing installs trust the old
public key).
