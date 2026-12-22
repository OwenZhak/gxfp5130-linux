#!/bin/bash
# Bind the Goodix GXFP3288:00 sensor on the Huawei MateBook X 2017 (WT-W09)
# to spidev and keep its SPI controller (pxa2xx-spi.3) awake.
# Run as root, before tools/probe_gxfp3288.py.
set -e

DEV_WTW09=spi-GXFP3288:00
SYS_WTW09=/sys/bus/spi/devices/$DEV_WTW09

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

if [ ! -e "$SYS_WTW09" ]; then
    echo "$DEV_WTW09 not present under /sys/bus/spi/devices/" >&2
    echo "check that the ACPI device exists:" >&2
    echo "    ls /sys/bus/acpi/devices/ | grep GXFP" >&2
    echo "and that it is enabled in the BIOS." >&2
    exit 1
fi

# our own out-of-tree module would hold the GPIO descriptors
if lsmod | grep -q '^gxfp '; then
    echo "unloading gxfp module (it holds the GPIO descriptors)"
    rmmod gxfp
fi

modprobe spidev

if [ ! -d "$SYS_WTW09/spidev" ] || [ -z "$(ls -A "$SYS_WTW09/spidev" 2>/dev/null)" ]; then
    echo spidev > "$SYS_WTW09/driver_override"
    echo "$DEV_WTW09" > /sys/bus/spi/drivers/spidev/bind
    sleep 0.3
fi

SPIDEV_WTW09="/dev/$(ls "$SYS_WTW09/spidev" | head -n 1)"

# keep the Sunrise Point-LP SPI controller (00:1e.3 / pxa2xx-spi.3) awake
echo on > /sys/bus/pci/devices/0000:00:1e.3/power/control
echo on > /sys/bus/platform/devices/pxa2xx-spi.3/power/control 2>/dev/null || true

ls -l "$SPIDEV_WTW09"
echo "ready -- now run: sudo python3 probe_gxfp3288.py"
