<!-- Copyright © 2026 Clover Terminal contributors. AGPL-3.0-or-later. -->
# Releasing Clover Terminal: updates with Sparkle 2

## Repository and update URLs

The public repository is `https://github.com/mistyoxvoid-dotcom/clover-terminal`.
The appcast of the latest release is
`https://github.com/mistyoxvoid-dotcom/clover-terminal/releases/latest/download/appcast.xml`.
If either URL changes, change all four places and keep them in step:

1. **About panel and Source Code menu item** — `macos/Sources/AppDelegate.swift`,
   constant `cloverSourceCodeURL`. The About panel shows it, and App/Help →
   Source Code opens `SOURCE.txt` next to the app.
2. **Shipped SOURCE.txt** — `macos/SOURCE.txt` (copied into
   `Contents/Resources/SOURCE.txt` by `macos/build.sh`).
3. **Sparkle feed** — `macos/Info.plist`, key `SUFeedURL`.
4. **Update appcast** — `dist/updates/appcast.xml` written by `macos/build.sh`:
   its enclosure points at `releases/download/v<version>/Clover-Terminal-<version>.zip`
   and its release notes link at `releases/tag/v<version>`. Rebuild after changing
   Info.plist.

`python3 macos/release-check.py "dist/macos/Clover Terminal.app"` scans the
binary's About string, `SOURCE.txt` and `Info.plist`. It exits 1 with a list
if a placeholder (`example.invalid`, `<CLOVER-REPO-URL-PLACEHOLDER>`) remains.
`CLOVER_RELEASE=1 ./macos/build.sh` runs that check at the end and stops the
build if it fails.

## Publishing a release

1. Build: `CLOVER_RELEASE=1 ./macos/build.sh` (ad-hoc signed unless
   `CODESIGN_IDENTITY` is set). It writes `dist/macos/Clover Terminal.app` and
   `dist/macos/Clover Terminal.dmg`, plus release-ready copies in `dist/updates/`:
   `Clover-Terminal-<version>.dmg`, `Clover-Terminal-<version>.zip` and
   `appcast.xml`.
2. Commit and push `main`, then create a GitHub release whose tag is `v<version>`
   (the version in `Cargo.toml`, here `0.14.1`) and upload three assets with
   these hyphenated names (GitHub turns spaces in uploaded names into dots and
   the links break): `Clover-Terminal-<version>.dmg`,
   `Clover-Terminal-<version>.zip` and `appcast.xml`. The feed and the enclosure
   are fetched from that tag; a different tag name breaks both.
3. Existing installs see the update on **Check for Updates…** only when the
   new build is signed with the same identity (a Developer ID). An ad-hoc
   build is only spread by a fresh download of the new `.dmg`.

## How the update flow works

1. `./macos/build.sh` builds the universal app and disk image as before,
   and now also writes `dist/updates/Clover Terminal-<version>.zip` (a
   zip of the signed `.app`) and `dist/updates/appcast.xml`, signed with
   the EdDSA key (`sparkle:edSignature` on the enclosure). The signature
   comes from `macos/vendor/bin/sign_update`, which reads the private key
   from your login Keychain. If no key is found the step warns and writes
   no appcast; the app and disk image still build.
2. Upload `appcast.xml` and the `.zip` to the GitHub release tagged
   `v<version>` (see "Publishing a release"). `SUFeedURL` reads the latest
   release's `appcast.xml` over https; the enclosure reads the `.zip` from that
   tag.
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
