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
(cd web && mkdir -p dist && deno task build)

step "PostgreSQL for the bundle"
if [ ! -x macos/vendor/pgsql/bin/postgres ] || [ ! -d macos/vendor/pgsql/share/postgresql ]; then
  ./macos/vendor-postgres.sh
else
  echo "already built"
fi

step "Native app bundle"
rm -rf "$APP" "$DMG"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin" "$APP/Contents/Resources/web"

# The app itself, for both architectures, joined with lipo.
# MODIFIED by Clover Terminal: every Swift file in macos/Sources is built, and
# the frameworks the new native features need are linked.
SWIFT_SOURCES=(macos/Sources/*.swift)
EXTRA_FRAMEWORKS=()
for framework in UserNotifications Sparkle AppKit Carbon Security; do
  if [ -d "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks/$framework.framework" ] || [ -f "macos/vendor/$framework.xcframework/macos-$framework/library/lib$framework.a" ]; then
    EXTRA_FRAMEWORKS+=(-framework "$framework")
  fi
done
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 \
    -target "$arch-apple-macos13.0" \
    -framework Cocoa -framework WebKit "${EXTRA_FRAMEWORKS[@]}" \
    -F macos/vendor \
    -o "$OUT/Clover-$arch" \
    "${SWIFT_SOURCES[@]}"
done
lipo -create "$OUT/Clover-arm64" "$OUT/Clover-x86_64" -output "$APP/Contents/MacOS/Clover"
rm -f "$OUT/Clover-arm64" "$OUT/Clover-x86_64"

cp macos/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
cp target/universal/tradoor-server target/universal/tradoor-recorder "$APP/Contents/Resources/bin/"
cp -R web/dist/. "$APP/Contents/Resources/web/"
# Menu bar icon (feature 2): a 36px black template clover, drawn once here.
swift macos/assets/make-menu-icon.swift "$APP/Contents/Resources/menu-icon.png" >/dev/null 2>&1 || echo "warning: menu icon not drawn (will fall back to a text glyph)"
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
for helper in "$APP/Contents/Resources/bin/"* "$APP/Contents/Resources/pgsql/bin/"* "$APP/Contents/Resources/pgsql/lib/"*.dylib; do
  codesign --force "${SIGN[@]}" "$helper" >/dev/null 2>&1 || echo "warning: could not sign $(basename "$helper")"
done
codesign --force "${SIGN[@]}" "$APP" >/dev/null 2>&1 || echo "warning: could not sign the app"
if codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
  echo "signature is valid"
else
  echo "warning: signature check failed (the app still runs on this Mac)"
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

printf '\nBuilt %s\n' "$APP"
printf 'Built %s\n' "$DMG"
printf 'Open the app with: open "%s"\n' "$APP"
printf 'Send the disk image: "%s"\n' "$DMG"
