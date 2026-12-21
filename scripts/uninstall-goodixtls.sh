#!/bin/sh
set -eu

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo $0)" >&2; exit 1; }

systemctl stop fprintd 2>/dev/null || true
rm -f /etc/modprobe.d/goodixtls-spidev.conf
rm -f /etc/modules-load.d/goodixtls-spidev.conf
rm -f /etc/udev/rules.d/60-gxfp3288-goodixtls.rules
rm -f /usr/lib/udev/rules.d/60-gxfp3288-goodixtls.rules
rm -f /etc/systemd/system/fprintd.service.d/goodixtls.conf
udevadm control --reload-rules 2>/dev/null || true
systemctl daemon-reload
systemctl try-restart fprintd 2>/dev/null || true
echo "Removed goodixtls system configs. If installed via pacman, also run: sudo pacman -R libfprint-goodixtls"
