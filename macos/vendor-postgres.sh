#!/usr/bin/env bash
# Builds the PostgreSQL that ships inside Clover Terminal.app, into
# macos/vendor/pgsql. Run by macos/build.sh when that folder is missing; you
# rarely need it alone.
#
# The build uses only macOS system libraries (no Homebrew, no ICU, no OpenSSL),
# so the result runs on a Mac with nothing installed. PostgreSQL finds its own
# share folder from the position of its program file, so the tree works from
# any path, including inside an app bundle.
#
# Both architectures are built and joined with lipo: Apple silicon and Intel.
# The Intel build is a cross-build (clang -arch x86_64), which needs no Rosetta.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
VERSION="${PG_VERSION:-18.1}"
DEST="$ROOT/macos/vendor/pgsql"
WORK="/tmp/tradoor-pg-build"
PREFIX="$WORK/prefix"
ARCHES=(arm64 x86_64)

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }

step "PostgreSQL $VERSION source"
mkdir -p "$WORK"
cd "$WORK"
if [ ! -f "postgresql-$VERSION.tar.bz2" ]; then
  curl -fsSLO "https://ftp.postgresql.org/pub/source/v$VERSION/postgresql-$VERSION.tar.bz2"
fi

for arch in "${ARCHES[@]}"; do
  step "Build for $arch"
  rm -rf "src-$arch" "$PREFIX" "out-$arch"
  mkdir -p "src-$arch"
  tar xf "postgresql-$VERSION.tar.bz2" -C "src-$arch" --strip-components=1
  (
    cd "src-$arch"
    # The same prefix for both builds: the two halves then name their libraries
    # the same way, and one install_name_tool pass fixes both.
    CC="clang -arch $arch" ./configure --prefix="$PREFIX" \
      --host="$arch-apple-darwin" --build="$(uname -m)-apple-darwin" \
      --without-icu --without-readline --without-zlib --without-openssl \
      --without-libxml --without-ldap --without-pam --without-gssapi \
      --without-bonjour --without-selinux --disable-nls > "$WORK/configure-$arch.log" 2>&1
    make -j"$(sysctl -n hw.ncpu)" > "$WORK/make-$arch.log" 2>&1
    make install > "$WORK/install-$arch.log" 2>&1
  )
  mv "$PREFIX" "out-$arch"
done

step "Prune to what the app needs"
rm -rf "$DEST"
mkdir -p "$DEST/bin" "$DEST/lib"
# Only the programs the app runs, plus psql and the dump tools for backups.
for tool in postgres initdb pg_ctl pg_isready psql createdb pg_dump pg_restore; do
  lipo -create "$WORK/out-arm64/bin/$tool" "$WORK/out-x86_64/bin/$tool" -output "$DEST/bin/$tool"
done
# libpq for the programs, and the loadable modules initdb needs
# (dict_snowball is used by the text search setup).
lipo -create "$WORK/out-arm64/lib/libpq.5.dylib" "$WORK/out-x86_64/lib/libpq.5.dylib" -output "$DEST/lib/libpq.5.dylib"
ln -s libpq.5.dylib "$DEST/lib/libpq.dylib"
mkdir -p "$DEST/lib/postgresql"
for module in "$WORK/out-arm64/lib/postgresql/"*.dylib; do
  name="$(basename "$module")"
  lipo -create "$module" "$WORK/out-x86_64/lib/postgresql/$name" -output "$DEST/lib/postgresql/$name"
done
# The data files are the same for both architectures.
cp -a "$WORK/out-arm64/share" "$DEST/share"
cp "$WORK/out-arm64/COPYRIGHT" "$DEST/COPYRIGHT" 2>/dev/null || cp "$WORK/src-arm64/COPYRIGHT" "$DEST/COPYRIGHT"

step "Make paths relative to the app"
# Programs and modules find libpq beside themselves, not in the build folder.
for file in "$DEST/bin/"* "$DEST/lib/postgresql/"*.dylib; do
  otool -L "$file" | awk 'NR>1 {print $1}' | while read -r dep; do
    case "$dep" in
      "$PREFIX"/*) install_name_tool -change "$dep" "@executable_path/../lib/${dep##*/}" "$file" ;;
    esac
  done
done
install_name_tool -id "@rpath/libpq.5.dylib" "$DEST/lib/libpq.5.dylib"

# Symbols are not needed and make the app big.
strip -x "$DEST/bin/"* "$DEST/lib/libpq.5.dylib" "$DEST/lib/postgresql/"*.dylib 2>/dev/null || true

leftover=$(otool -L "$DEST/bin/"* "$DEST/lib/postgresql/"*.dylib | grep -c "$WORK" || true)
if [ "$leftover" != "0" ]; then
  echo "error: the build folder is still a library path; the app would fail on another Mac" >&2
  exit 1
fi
for file in "$DEST/bin/"* "$DEST/lib/libpq.5.dylib"; do
  if ! lipo -info "$file" | grep -q "x86_64 arm64\|arm64 x86_64"; then
    echo "error: $(basename "$file") is not universal" >&2
    exit 1
  fi
done

step "Result"
du -sh "$DEST"
lipo -info "$DEST/bin/postgres"
echo "PostgreSQL $VERSION is in ${DEST#$ROOT/}"
