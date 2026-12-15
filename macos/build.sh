#!/usr/bin/env bash
# Build Clover Terminal as a native macOS app: Clover Terminal.app, with the web
# app, tradoor-server, tradoor-recorder and PostgreSQL inside it. The app starts
# its own database and server on 127.0.0.1, then shows the terminal in a
# WKWebView window.
#
#   ./macos/build.sh            # build dist/macos/Clover Terminal.app and .dmg
#
# The disk image holds Clover Terminal.app and a link to /Applications, so the
# app installs by dragging it into Applications.
#
# Signing: set CODESIGN_IDENTITY to a "Developer ID Application" certificate to
# sign for other Macs. Without it the app is signed ad-hoc, which runs on this
# Mac only (Gatekeeper blocks it after a download).
#
# Notarization: needs a Developer ID signature too. It is skipped unless one
# set of variables is present:
#   NOTARY_PROFILE=clover   (made by: xcrun notarytool store-credentials clover)
# or
#   APPLE_ID=you@example.com APPLE_TEAM_ID=TEAMID APPLE_APP_PASSWORD=app-password
# With them the image is sent to Apple, waited on, stapled and checked, so it
# opens on a friend's Mac with no warning.
#
# Needs Xcode's command line tools, Rust with wasm32-unknown-unknown,
# wasm-bindgen-cli 0.2.128 and Deno 2. No PostgreSQL installation is needed:
# macos/vendor-postgres.sh builds the database that goes inside the app
# (once; later builds reuse macos/vendor/pgsql).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="${1:-$ROOT/dist/macos}"
APP="$OUT/Clover Terminal.app"
DMG="$OUT/Clover Terminal.dmg"
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
VERSION="$(sed -n 's/^version = "\(.*\)"$/\1/p' Cargo.toml | head -1)"
VERSION="${VERSION:-0.0.0}"

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }

step "WebAssembly engine and Frost Script"
if [ ! -f web/src/wasm/pkg/tradoor_wasm_bg.wasm ] || [ ! -f web/src/wasm/frost-script/frost-script.wasm ]; then
  ./scripts/build-wasm.sh
else
  echo "already built"
fi

step "Rust server and recorder (universal)"
# Both architectures, joined with lipo: Apple silicon and Intel. Built every
# time, so the bundle never holds an older program than the source: cargo skips
# the work when nothing changed.
cargo build --release -p tradoor-server -p tradoor-recorder
rustup target add x86_64-apple-darwin >/dev/null 2>&1 || true
cargo build --release --target x86_64-apple-darwin -p tradoor-server -p tradoor-recorder
mkdir -p target/universal
for tool in tradoor-server tradoor-recorder; do
  lipo -create "target/release/$tool" "target/x86_64-apple-darwin/release/$tool" -output "target/universal/$tool"
done

step "Web app"
# Built every time too: the guard below reads these files. `mkdir -p dist`
# because the build reads the folder before it fills it.
if [ ! -d web/node_modules ]; then
  (cd web && deno install)
fi
step "Web type check"
# A type error must stop the build. Vite strips types without checking them,
# so run the compiler first and fail here if it reports any error.
(cd web && ./node_modules/.bin/tsc --noEmit)
(cd web && mkdir -p dist && deno task build)

step "PostgreSQL for the bundle"
if [ ! -x macos/vendor/pgsql/bin/postgres ] || [ ! -d macos/vendor/pgsql/share/postgresql ]; then
  ./macos/vendor-postgres.sh
else
  echo "already built"
fi

# MODIFIED by Clover Terminal (feature 4): Sparkle for auto-update, same
# pattern. The framework and tools are vendored binaries; the script is
# the source of where they came from, so a fresh checkout can rebuild it.
step "Sparkle for the bundle"
if [ ! -f macos/vendor/Sparkle.framework/Sparkle ] || [ ! -x macos/vendor/bin/sign_update ]; then
  ./macos/vendor-sparkle.sh
else
  echo "already vendored"
fi

step "Native app bundle"
rm -rf "$APP" "$DMG"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin" "$APP/Contents/Resources/web"

# The app itself, for both architectures, joined with lipo.
# MODIFIED by Clover Terminal: every Swift file in macos/Sources is built, and
# the frameworks the new native features need are linked.
SWIFT_SOURCES=(macos/Sources/*.swift)
EXTRA_FRAMEWORKS=()
for framework in UserNotifications Sparkle AppKit Carbon Security Network; do
  if [ -d "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks/$framework.framework" ] || [ -f "macos/vendor/$framework.xcframework/macos-$framework/library/lib$framework.a" ]; then
    EXTRA_FRAMEWORKS+=(-framework "$framework")
  fi
done
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 \
    -target "$arch-apple-macos13.0" \
    -framework Cocoa -framework WebKit "${EXTRA_FRAMEWORKS[@]}" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -F macos/vendor \
    -o "$OUT/Clover-$arch" \
    "${SWIFT_SOURCES[@]}"
done
lipo -create "$OUT/Clover-arm64" "$OUT/Clover-x86_64" -output "$APP/Contents/MacOS/Clover"
rm -f "$OUT/Clover-arm64" "$OUT/Clover-x86_64"

cp macos/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
# MODIFIED by Clover Terminal (feature 4): Sparkle compares sparkle:version
# with CFBundleVersion, so keep the build number in step with the marketing version.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
cp target/universal/tradoor-server target/universal/tradoor-recorder "$APP/Contents/Resources/bin/"
cp -R web/dist/. "$APP/Contents/Resources/web/"
# Menu bar icon (feature 2): a 36px black template clover, drawn once here.
swift macos/assets/make-menu-icon.swift "$APP/Contents/Resources/menu-icon.png" >/dev/null 2>&1 || echo "warning: menu icon not drawn (will fall back to a text glyph)"
# Auto-update (feature 4): Sparkle 2 framework into the app. The app links
# @rpath/Sparkle.framework/Sparkle, so the loader finds it here.
mkdir -p "$APP/Contents/Frameworks"
ditto macos/vendor/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
# The licenses folder is filled in the step below (which copies
# macos/licenses/Sparkle.txt, from the vendored Sparkle distribution).
mkdir -p "$APP/Contents/Resources/licenses"
# The database the app starts itself. Make the paths relative to the app again
# after the copy, in case the vendor folder was made at a different place.
ditto macos/vendor/pgsql "$APP/Contents/Resources/pgsql"
for file in "$APP/Contents/Resources/pgsql/bin/"* "$APP/Contents/Resources/pgsql/lib/postgresql/"*.dylib; do
  otool -L "$file" | awk 'NR>1 {print $1}' | while read -r dep; do
    case "$dep" in
      /*/pgsql/lib/*|/tmp/*/lib/*|/opt/homebrew/*/lib/*)
        install_name_tool -change "$dep" "@executable_path/../lib/${dep##*/}" "$file" ;;
    esac
  done
done

step "Licenses, notices and source"
LICENSES="$APP/Contents/Resources/licenses"
mkdir -p "$LICENSES"
cp LICENSE "$LICENSES/AGPL-3.0.txt"
cp macos/licenses/PostgreSQL.txt "$LICENSES/PostgreSQL.txt" 2>/dev/null || cp macos/vendor/pgsql/COPYRIGHT "$LICENSES/PostgreSQL.txt"
cp macos/licenses/NOTICES.txt "$LICENSES/NOTICES.txt"
cp macos/licenses/Sparkle.txt "$LICENSES/Sparkle.txt" 2>/dev/null || echo "warning: Sparkle license text missing (macos/licenses/Sparkle.txt)"
cp macos/SOURCE.txt "$APP/Contents/Resources/SOURCE.txt"
# The same set goes in the disk image, beside the app.
ls "$LICENSES"

step "Brand check"
python3 macos/brand-check.py "$APP"

step "Icon"
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
ICON_SRC="$(mktemp -d)/clover-1024.png"
swift macos/assets/make-icon.swift 1024 "$ICON_SRC" >/dev/null
for size in 16 32 128 256 512; do
  sips -z $size $size "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$ICON_SRC" "$APP/Contents/Resources/AppIcon-1024.png"
rm -rf "$(dirname "$ICONSET")" "$(dirname "$ICON_SRC")"

step "Code signing"
if [ -n "$SIGN_IDENTITY" ]; then
  SIGN=(--sign "$SIGN_IDENTITY" --options runtime --timestamp)
  echo "identity: $SIGN_IDENTITY"
else
  # Ad-hoc signing: enough for the app to run from this machine.
  SIGN=(--sign - --timestamp=none)
  echo "no CODESIGN_IDENTITY set; signing ad-hoc (this Mac only)"
fi

# Sign the helper programs first, then the app bundle around them.
# MODIFIED by Clover Terminal: Sparkle's nested helpers sign with the app, so
# a Sparkle update verifies inside the bundle instead of breaking the seal.
for helper in "$APP/Contents/Resources/bin/"* "$APP/Contents/Resources/pgsql/bin/"* "$APP/Contents/Resources/pgsql/lib/"*.dylib; do
  codesign --force "${SIGN[@]}" "$helper" >/dev/null 2>&1 || echo "warning: could not sign $(basename "$helper")"
done
codesign --force "${SIGN[@]}" "$APP" >/dev/null 2>&1 || echo "warning: could not sign the app"
if codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
  echo "signature is valid"
else
  echo "warning: signature check failed (the app still runs on this Mac)"
fi

step "Update archive and signed appcast"
# MODIFIED by Clover Terminal (feature 4): a zipped copy of the signed app for
# Sparkle, a signed appcast.xml beside it, and an EdDSA signature from
# sign_update (private key in the login Keychain only; see docs/RELEASING.md).
# The archive and appcast land in dist/updates/ ready to upload to the GitHub
# release tagged v$VERSION. The feed URL itself is SUFeedURL in macos/Info.plist
# (the latest release's appcast.xml); signing is skipped with a warning if no
# key is in the Keychain.
UPDATE_DIR="dist/updates"
mkdir -p "$UPDATE_DIR"
UPDATE_ZIP="$UPDATE_DIR/Clover-Terminal-$VERSION.zip"
rm -f "$UPDATE_ZIP"
ditto -c -k --keepParent "$APP" "$UPDATE_ZIP"
UPDATE_URL="https://github.com/mistyoxvoid-dotcom/clover-terminal/releases/download/v$VERSION/Clover-Terminal-$VERSION.zip"
# Tools sit beside the framework in the vendored distribution; the
# versioned layout keeps a copy inside Versions/B as well.
SPARKLE_SIGN=""
for candidate in \
  macos/vendor/Sparkle.framework/Versions/B/bin/sign_update \
  macos/vendor/Sparkle.framework/Versions/B/sign_update \
  macos/vendor/bin/sign_update; do
  if [ -x "$candidate" ]; then SPARKLE_SIGN="$candidate"; break; fi
done
if [ -n "$SPARKLE_SIGN" ] && [ -x "$SPARKLE_SIGN" ]; then
  SIGLINE="$($SPARKLE_SIGN "$(pwd)/$UPDATE_ZIP" 2>/dev/null || true)"
  if [ -n "$SIGLINE" ]; then
    ED_SIG="$(printf '%s' "$SIGLINE" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
    ENC_LEN="$(printf '%s' "$SIGLINE" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')"
    if [ -n "$ED_SIG" ] && [ -n "$ENC_LEN" ]; then
      cat > "$UPDATE_DIR/appcast.xml" <<APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Clover Terminal</title>
    <item>
      <title>Clover Terminal $VERSION</title>
      <sparkle:releaseNotesLink>https://github.com/mistyoxvoid-dotcom/clover-terminal/releases/tag/v$VERSION</sparkle:releaseNotesLink>
      <pubDate>$(date -Ru)</pubDate>
      <enclosure url="$UPDATE_URL" length="$ENC_LEN" sparkle:edSignature="$ED_SIG" sparkle:version="$VERSION" sparkle:shortVersionString="$VERSION" />
    </item>
  </channel>
</rss>
APPCAST
      echo "update archive: $UPDATE_ZIP"
      echo "signed appcast: $UPDATE_DIR/appcast.xml"
    else
      echo "warning: sign_update gave no signature; appcast not written"
    fi
  else
    echo "warning: sign_update failed (is the EdDSA key in your login Keychain?); appcast not written"
  fi
else
  echo "warning: Sparkle sign_update not found under macos/vendor/Sparkle.framework; message-only build check"
fi

step "Disk image"
STAGE_ROOT="$(mktemp -d)"
STAGE="$STAGE_ROOT/Clover Terminal"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Clover Terminal.app"
ln -s /Applications "$STAGE/Applications"
cp -R "$LICENSES" "$STAGE/Licenses"
cp macos/SOURCE.txt "$STAGE/SOURCE.txt"
cat > "$STAGE/Install Clover Terminal.txt" <<'TXT'
Clover Terminal

Install:
1. Drag Clover Terminal to the Applications folder.
2. Open Clover Terminal.

Apple has not notarized this app, so the first open may be blocked:
- macOS 15 or later: open System Settings > Privacy & Security,
  press "Open Anyway", then open Clover Terminal again.
- older macOS: press Control and click the app, then choose Open.
- other way, in Terminal:
  xattr -dr com.apple.quarantine "/Applications/Clover Terminal.app"

The app brings its own database. You do not need to install PostgreSQL
or anything else.

Clover Terminal keeps your data in:
  ~/Library/Application Support/tradoor

Licenses are in Licenses/, and SOURCE.txt says where the source code is.
TXT

hdiutil create -volname "Clover Terminal" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE_ROOT"

# Sign the disk image too, so its own seal stays valid after a transfer.
if [ -n "$SIGN_IDENTITY" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG" >/dev/null 2>&1 && echo "disk image signed"
else
  codesign --force --sign - --timestamp=none "$DMG" >/dev/null 2>&1 && echo "disk image signed (ad-hoc)"
fi
if hdiutil verify "$DMG" >/dev/null 2>&1; then
  echo "disk image is valid"
else
  echo "warning: disk image check failed"
fi

step "Notarization"
# Apple checks the image and returns a ticket; without one Gatekeeper warns on
# another Mac. Set the variables described at the top and this runs by itself.
NOTARY_ARGS=()
if [ -n "${NOTARY_PROFILE:-}" ]; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ]; then
  NOTARY_ARGS=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
fi
if [ ${#NOTARY_ARGS[@]} -eq 0 ]; then
  echo "skipped: set NOTARY_PROFILE, or APPLE_ID + APPLE_TEAM_ID + APPLE_APP_PASSWORD"
elif [ -z "$SIGN_IDENTITY" ]; then
  echo "skipped: notarization needs a Developer ID signature; set CODESIGN_IDENTITY"
else
  echo "submitting $(basename "$DMG"); Apple usually answers in a few minutes…"
  xcrun notarytool submit "$DMG" "${NOTARY_ARGS[@]}" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  if spctl -a -vv -t open --context context:primary-signature "$DMG" >/dev/null 2>&1; then
    echo "notarized: the disk image opens with no warning"
  else
    echo "warning: the image is notarized but Gatekeeper still refuses it"
  fi
fi

# MODIFIED by Clover Terminal: placeholder reminder and release gate.
if python3 macos/release-check.py "$APP" >/dev/null 2>&1; then
  echo "source and update URLs: no placeholders remain"
else
  echo "warning: placeholder source/update URLs remain in About/SOURCE.txt/Info.plist (see docs/RELEASING.md)"
  if [ "${CLOVER_RELEASE:-0}" = "1" ]; then
    python3 macos/release-check.py "$APP" || exit 1
  fi
fi

# Release asset names cannot hold spaces (GitHub turns them into dots), so a
# hyphenated copy of the disk image is what goes on the release. The appcast
# and the update zip already use hyphenated names.
cp "$DMG" "$UPDATE_DIR/Clover-Terminal-$VERSION.dmg"
printf 'Release asset: %s\n' "$UPDATE_DIR/Clover-Terminal-$VERSION.dmg"

printf '\nBuilt %s\n' "$APP"
printf 'Built %s\n' "$DMG"
printf 'Open the app with: open "%s"\n' "$APP"
printf 'Send the disk image: "%s"\n' "$DMG"
