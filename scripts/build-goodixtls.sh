#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR="$ROOT/build-goodixtls"

if [ -d "$BUILD_DIR" ]; then
  meson setup --reconfigure "$BUILD_DIR" "$ROOT/libfprint" \
    --prefix=/usr \
    --buildtype=release \
    -Ddrivers=goodixtls \
    -Ddoc=false \
    -Dgtk-examples=false \
    -Dintrospection=false \
    -Dudev_rules=disabled \
    -Dudev_hwdb=disabled
else
  meson setup "$BUILD_DIR" "$ROOT/libfprint" \
    --prefix=/usr \
    --buildtype=release \
    -Ddrivers=goodixtls \
    -Ddoc=false \
    -Dgtk-examples=false \
    -Dintrospection=false \
    -Dudev_rules=disabled \
    -Dudev_hwdb=disabled
fi

meson compile -C "$BUILD_DIR"
printf 'Built libfprint (goodixtls) in %s\n' "$BUILD_DIR"

# Run the TLS-PSK interoperability test suite (CBC/GCM + legacy hello).
if command -v gcc >/dev/null 2>&1 && pkg-config --exists gio-2.0 openssl; then
  TEST_BIN="$BUILD_DIR/test-goodixtls"
  # shellcheck disable=SC2046
  gcc -Wall -O2 \
    -I"$ROOT/libfprint/libfprint/drivers/goodixtls" \
    $(pkg-config --cflags gio-2.0 openssl) \
    "$ROOT/tools/goodixtls-matebook-x/test-tls.c" \
    "$ROOT/libfprint/libfprint/drivers/goodixtls/goodix_tls.c" \
    -o "$TEST_BIN" \
    $(pkg-config --libs gio-2.0 openssl)
  echo "Running TLS-PSK unit tests..."
  "$TEST_BIN"
else
  echo "Skipping test-tls (missing gcc, gio-2.0, or openssl)." >&2
fi
