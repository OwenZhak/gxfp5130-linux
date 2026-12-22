#!/bin/sh
set -u

errors=0
warnings=0

ok()   { printf 'OK    %s\n' "$*"; }
warn() { printf 'WARN  %s\n' "$*"; warnings=$((warnings + 1)); }
fail() { printf 'FAIL  %s\n' "$*"; errors=$((errors + 1)); }

if [ -e /sys/bus/acpi/devices/GXFP3288:00 ]; then
  ok "ACPI device GXFP3288:00 detected (MateBook X WT-W09)"
elif [ -e /sys/bus/acpi/devices/GXFP5187:00 ]; then
  ok "ACPI device GXFP5187:00 detected"
else
  fail "Neither GXFP3288:00 nor GXFP5187:00 ACPI device detected"
fi

spi_dev=""
for d in /sys/bus/spi/devices/spi-GXFP3288:* /sys/bus/spi/devices/spi-GXFP5187:*; do
  if [ -e "$d" ]; then
    spi_dev="$d"
    break
  fi
done
if [ -n "$spi_dev" ]; then
  ok "SPI device present: $spi_dev"
  if [ -e "$spi_dev/driver" ]; then
    drv=$(basename "$(readlink -f "$spi_dev/driver")")
    if [ "$drv" = "spidev" ]; then
      ok "SPI device bound to spidev"
    else
      warn "SPI device bound to '$drv' (expected spidev)"
    fi
  else
    warn "SPI device not bound yet (run sudo ./scripts/install-goodixtls.sh)"
  fi
else
  fail "No spi-GXFP3288:* or spi-GXFP5187:* device found"
fi

if [ -r /sys/module/spidev/parameters/bufsiz ]; then
  bufsiz=$(cat /sys/module/spidev/parameters/bufsiz)
  if [ "$bufsiz" -ge 65536 ]; then
    ok "spidev bufsiz=$bufsiz"
  else
    warn "spidev bufsiz=$bufsiz (needs >= 65536 for Goodix image frames)"
  fi
else
  warn "spidev module not loaded yet"
fi

if [ -e /dev/gpiochip0 ]; then
  ok "/dev/gpiochip0 present"
else
  fail "/dev/gpiochip0 missing"
fi

if [ -d "/usr/lib/modules/$(uname -r)/build" ]; then
  ok "kernel headers available for $(uname -r)"
else
  warn "kernel headers missing for $(uname -r) (only needed for optional kernel-goodixtls/)"
fi

for cmd in meson ninja pkg-config gcc python3; do
  if command -v "$cmd" >/dev/null 2>&1; then
    ok "tool available: $cmd"
  else
    warn "missing tool: $cmd"
  fi
done

if command -v pkg-config >/dev/null 2>&1; then
  for dep in glib-2.0 gio-2.0 gusb gudev-1.0; do
    if pkg-config --exists "$dep"; then
      ok "pkg-config dep available: $dep ($(pkg-config --modversion "$dep"))"
    else
      warn "missing pkg-config dep: $dep"
    fi
  done
  if pkg-config --atleast-version=3.0 openssl; then
    ok "pkg-config dep available: openssl ($(pkg-config --modversion openssl))"
  elif pkg-config --exists openssl; then
    fail "openssl >= 3.0 required, found $(pkg-config --modversion openssl)"
  else
    warn "missing pkg-config dep: openssl (>= 3.0)"
  fi
fi

fprintd_bin=""
for cand in /usr/lib/fprintd /usr/libexec/fprintd; do
  if [ -x "$cand" ]; then
    fprintd_bin="$cand"
    break
  fi
done
if [ -n "$fprintd_bin" ]; then
  ok "fprintd installed: $fprintd_bin"
elif command -v fprintd >/dev/null 2>&1; then
  ok "fprintd installed: $(command -v fprintd)"
else
  warn "fprintd not installed (sudo pacman -S fprintd)"
fi

libfp=$(ls /usr/lib/libfprint-2.so* 2>/dev/null | head -n 1 || true)
if [ -n "$libfp" ]; then
  if strings "$libfp" 2>/dev/null | grep -q 'GXFP3288'; then
    ok "installed $libfp includes goodixtls (GXFP3288)"
  else
    warn "installed $libfp does not appear to include GXFP3288 goodixtls driver yet"
  fi
else
  warn "libfprint-2.so not found in /usr/lib"
fi

printf '\nSummary: %d error(s), %d warning(s)\n' "$errors" "$warnings"
[ "$errors" -eq 0 ]
