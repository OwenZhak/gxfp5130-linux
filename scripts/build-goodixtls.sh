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
