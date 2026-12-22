#!/bin/sh
set -eu

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo $0)" >&2; exit 1; }

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FROM_BUILD=0
if [ "${1:-}" = "--from-build" ]; then
  FROM_BUILD=1
fi

if [ "$FROM_BUILD" -eq 1 ]; then
  BUILD_DIR="$ROOT/build-goodixtls"
  [ -d "$BUILD_DIR" ] || { echo "Run ./scripts/build-goodixtls.sh first." >&2; exit 1; }
  systemctl stop fprintd 2>/dev/null || true
  meson install -C "$BUILD_DIR"
  ldconfig
fi

# Detect the real fprintd binary path (Arch/Omarchy: /usr/lib/fprintd, Ubuntu: /usr/libexec/fprintd).
FPRINTD_BIN=""
for cand in /usr/lib/fprintd /usr/libexec/fprintd; do
  if [ -x "$cand" ]; then
    FPRINTD_BIN="$cand"
    break
  fi
done
if [ -z "$FPRINTD_BIN" ]; then
  FPRINTD_BIN=$(command -v fprintd || true)
fi
[ -n "$FPRINTD_BIN" ] || { echo "fprintd binary not found (install fprintd)." >&2; exit 1; }

# System configs for spidev buffer size, auto-load, udev binding, and fprintd cgroup.
install -Dm644 "$ROOT/config/goodixtls-spidev.conf" /etc/modprobe.d/goodixtls-spidev.conf
install -d /etc/modules-load.d
printf 'spidev\n' > /etc/modules-load.d/goodixtls-spidev.conf
install -Dm644 "$ROOT/config/60-gxfp3288-goodixtls.rules" /etc/udev/rules.d/60-gxfp3288-goodixtls.rules

install -d /etc/systemd/system/fprintd.service.d
sed "s|^ExecStart=/usr/lib/fprintd --no-timeout|ExecStart=$FPRINTD_BIN --no-timeout|" \
  "$ROOT/config/fprintd-goodixtls.conf" > /etc/systemd/system/fprintd.service.d/goodixtls.conf
chmod 644 /etc/systemd/system/fprintd.service.d/goodixtls.conf

# Unload out-of-tree diagnostic gxfp module if present (it holds the GPIO descriptors).
if lsmod | grep -q '^gxfp '; then
  echo "Unloading diagnostic gxfp module..."
  rmmod gxfp
fi

# Load spidev with bufsiz >= 65536 (required for ~22 kB image frames).
if [ -d /sys/module/spidev ]; then
  cur_bufsiz=$(cat /sys/module/spidev/parameters/bufsiz 2>/dev/null || echo 0)
  if [ "$cur_bufsiz" -lt 65536 ]; then
    systemctl stop fprintd 2>/dev/null || true
    modprobe -r spidev || {
      echo "Cannot unload spidev; close fingerprint apps and retry." >&2
      exit 1
    }
    modprobe spidev bufsiz=65536
  fi
else
  modprobe spidev bufsiz=65536
fi

udevadm control --reload-rules
systemctl daemon-reload

# Bind GXFP3288/GXFP5187 SPI device to spidev now.
for devpath in /sys/bus/spi/devices/spi-GXFP3288:* /sys/bus/spi/devices/spi-GXFP5187:*; do
  [ -e "$devpath" ] || continue
  devname=$(basename "$devpath")
  if [ -e "$devpath/driver" ]; then
    cur_drv=$(basename "$(readlink -f "$devpath/driver")")
    if [ "$cur_drv" != "spidev" ]; then
      echo "$devname" > "$devpath/driver/unbind"
    fi
  fi
  echo spidev > "$devpath/driver_override"
  if [ ! -e "$devpath/driver" ]; then
    echo "$devname" > /sys/bus/spi/drivers/spidev/bind
  fi
  echo "Bound $devname to spidev."
done

if ! systemctl restart fprintd; then
  echo "ERROR: fprintd failed to restart." >&2
  systemctl status fprintd --no-pager >&2 || true
  journalctl -u fprintd -n 40 --no-pager >&2 || true
  exit 1
fi

echo "goodixtls setup complete (fprintd=$FPRINTD_BIN). Test with: fprintd-enroll && fprintd-verify"
