#!/usr/bin/env bash
# Builds the PostgreSQL that ships inside Tradoor.app, into macos/vendor/pgsql.
# Run by macos/build.sh when that folder is missing; you rarely need it alone.
#
# The build uses only macOS system libraries (no Homebrew, no ICU, no OpenSSL),
# so the result runs on a Mac with nothing installed. PostgreSQL finds its own
# share folder from the position of its program file, so the tree works from
# any path, including inside an app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
VERSION="${PG_VERSION:-18.1}"
DEST="$ROOT/macos/vendor/pgsql"
WORK="/tmp/tradoor-pg-build"
PREFIX="$WORK/prefix"

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }

step "PostgreSQL $VERSION source"
mkdir -p "$WORK"
cd "$WORK"
if [ ! -f "postgresql-$VERSION.tar.bz2" ]; then
  curl -fsSLO "https://ftp.postgresql.org/pub/source/v$VERSION/postgresql-$VERSION.tar.bz2"
fi
rm -rf "postgresql-$VERSION" "$PREFIX"
tar xf "postgresql-$VERSION.tar.bz2"
cd "postgresql-$VERSION"

step "Configure and build"
./configure --prefix="$PREFIX" \
  --without-icu --without-readline --without-zlib --without-openssl \
  --without-libxml --without-ldap --without-pam --without-gssapi \
  --without-bonjour --without-selinux --disable-nls > "$WORK/configure.log" 2>&1
make -j"$(sysctl -n hw.ncpu)" > "$WORK/make.log" 2>&1
make install > "$WORK/install.log" 2>&1

step "Prune to what the app needs"
rm -rf "$DEST"
mkdir -p "$DEST/bin" "$DEST/lib" "$DEST/share"
# Only the programs the app runs, plus psql and the dump tools for backups.
for tool in postgres initdb pg_ctl pg_isready psql createdb pg_dump pg_restore; do
  cp "$PREFIX/bin/$tool" "$DEST/bin/"
done
# libpq for the programs, and the loadable modules initdb needs
# (dict_snowball is used by the text search setup).
cp -a "$PREFIX/lib/libpq.5.dylib" "$DEST/lib/"
ln -s libpq.5.dylib "$DEST/lib/libpq.dylib"
cp -a "$PREFIX/lib/postgresql" "$DEST/lib/"
rm -rf "$DEST/lib/postgresql/pgxs"
cp -a "$PREFIX/share/postgresql" "$DEST/share/"

step "Make paths relative to the app"
# Programs and modules find libpq beside themselves, not in the build folder.
for file in "$DEST/bin/"* "$DEST/lib/postgresql/"*.dylib; do
  otool -L "$file" | awk 'NR>1 {print $1}' | while read -r dep; do
    case "$dep" in
      "$PREFIX"/*) install_name_tool -change "$dep" "@executable_path/../lib/${dep##*/}" "$file" ;;
    esac
  done
done
if [ -n "$(otool -L "$DEST/lib/postgresql/"*.dylib | grep "$PREFIX" || true)" ]; then
  echo "error: a module still points at the build folder" >&2
  exit 1
fi
install_name_tool -id "@rpath/libpq.5.dylib" "$DEST/lib/libpq.5.dylib"

# Symbols are not needed and make the app big.
strip -x "$DEST/bin/"* "$DEST/lib/libpq.5.dylib" "$DEST/lib/postgresql/"*.dylib 2>/dev/null || true

leftover=$(otool -L "$DEST/bin/"* "$DEST/lib/postgresql/"*.dylib | grep -c "$WORK" || true)
if [ "$leftover" != "0" ]; then
  echo "error: the build folder is still a library path; the app would fail on another Mac" >&2
  exit 1
fi

step "Result"
du -sh "$DEST"
echo "PostgreSQL $VERSION is in ${DEST#$ROOT/}"
