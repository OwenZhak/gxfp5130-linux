#!/usr/bin/env python3
"""
First-contact probe for the Huawei MateBook X 2017 (WT-W09) Goodix GXFP3288:00.

Verified hardware facts (Sunrise Point-LP, INT344B:00, pxa2xx-spi.3):
  - spidev node : /dev/spidev0.0 (spi-GXFP3288:00)
  - SPI mode    : 0x00 (active-low CS; SPI_CS_HIGH stays silent)
  - Reset GPIO  : gpiochip0 line 58 (UART0_RTSB, active-LOW: 1=run, 0=reset)
  - IRQ GPIO    : gpiochip0 line 23 (ISH_GP_5, active-LOW: idles 1, drops to 0)
  - Framing     : single-transfer writes (header + body in one CS assertion)
  - Firmware    : GF3288_ST411SEC_APP_10021 (GF3288 die + STM32F411 MCU)

Note: unlike GXFP51A0, this firmware returns a 6-byte ACK body after the 4-byte
ACK header (e.g. a0 06 00 a6 -> b0 03 00 a8 03 4c), so the full ACK body is
drained before reading the firmware-version frame.

Run as root after tools/bind-spidev-wtw09.sh.
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spidev_raw import Spi
from gpio_raw import GpioLine

WTW09_SPIDEV = "/dev/spidev0.0"
WTW09_GPIOCHIP = "/dev/gpiochip0"
WTW09_RESET_LINE = 58
WTW09_IRQ_LINE = 23

WTW09_PREAMBLE_00 = bytes.fromhex("a00800a8" "0005000000000088")
WTW09_PREAMBLE_01 = bytes.fromhex("a00800a8" "0105000000000088")
WTW09_FW_VERSION = bytes.fromhex("a00600a6" "a8030070dcb3")


def check_frames():
    for frame in (WTW09_PREAMBLE_00, WTW09_FW_VERSION):
        assert frame[3] == sum(frame[:3]) & 0xFF, frame.hex()
        assert frame[1] | (frame[2] << 8) == len(frame) - 4, frame.hex()
    body = WTW09_FW_VERSION[4:]
    assert body[-1] == (0xAA - sum(body[:-1])) & 0xFF


def wtw09_exchange(spi, irq, delay_scale, preamble):
    """Send preamble + FIRMWARE_VERSION and read full ACK + firmware reply."""
    lines = []
    responded = False
    sleep_ms = lambda ms: time.sleep(ms * delay_scale / 1000.0)

    spi.duplex(preamble)
    sleep_ms(8)
    spi.duplex(WTW09_FW_VERSION)
    sleep_ms(10)

    ack_hdr = spi.duplex(b"\xff" * 4)
    lines.append("ack_hdr  %s  irq=%d" % (ack_hdr.hex(" "), irq.get()))
    ack_len = ack_hdr[1] | (ack_hdr[2] << 8)
    if ((ack_hdr[0] >> 4) in (0xA, 0xB)
            and ack_hdr[3] == (sum(ack_hdr[:3]) & 0xFF)
            and 0 < ack_len <= 64):
        time.sleep(0.0002)
        ack_body = spi.duplex(b"\xff" * ack_len)
        lines.append("ack_body %s  irq=%d" % (ack_body.hex(" "), irq.get()))
        responded = True

    sleep_ms(5)
    fw_hdr = spi.duplex(b"\xff" * 4)
    lines.append("hdr      %s  irq=%d" % (fw_hdr.hex(" "), irq.get()))
    if set(ack_hdr + fw_hdr) != {0xFF}:
        responded = True

    fw_ok = (fw_hdr[3] == (sum(fw_hdr[:3]) & 0xFF)
             and (fw_hdr[0] >> 4) in (0xA, 0xB))
    fw_len = fw_hdr[1] | (fw_hdr[2] << 8)
    if fw_ok and 0 < fw_len <= 2048:
        time.sleep(0.0002)
        fw_body = spi.duplex(b"\xff" * fw_len)
        lines.append("body     %s  %r" % (fw_body.hex(" "), fw_body[3:]))
        responded = True

    return lines, responded


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--spidev", default=WTW09_SPIDEV,
                    help="spidev node (default: %s)" % WTW09_SPIDEV)
    ap.add_argument("--gpiochip", default=WTW09_GPIOCHIP,
                    help="gpiochip device (default: %s)" % WTW09_GPIOCHIP)
    ap.add_argument("--reset", type=int, default=WTW09_RESET_LINE,
                    help="active-LOW reset GPIO line (default: %d)" % WTW09_RESET_LINE)
    ap.add_argument("--irq", type=int, default=WTW09_IRQ_LINE,
                    help="active-LOW IRQ GPIO line (default: %d)" % WTW09_IRQ_LINE)
    args = ap.parse_args()

    if os.geteuid() != 0:
        sys.exit("run as root")
    if not os.path.exists(args.spidev):
        sys.exit("%s missing -- run sudo ./bind-spidev-wtw09.sh first" % args.spidev)

    check_frames()
    print("### Huawei MateBook X 2017 (WT-W09) GXFP3288 probe  %s"
          % time.strftime("%Y-%m-%d %H:%M:%S"))
    print("### spidev=%s  gpiochip=%s  reset=%d (active-LOW)  irq=%d (active-LOW)"
          % (args.spidev, args.gpiochip, args.reset, args.irq))

    irq = GpioLine(args.gpiochip, args.irq, output=False)
    rst = GpioLine(args.gpiochip, args.reset, output=True, value=0)
    try:
        # Release active-LOW reset (0 -> 1) and wait for STM32F411 boot.
        time.sleep(0.5)
        rst.set(1)
        time.sleep(0.6)

        hits = 0
        total = 0
        for speed in (10_000_000, 1_000_000):
            for scale in (1.0, 2.0):
                for pname, pre in (("pre 00", WTW09_PREAMBLE_00),
                                   ("pre 01", WTW09_PREAMBLE_01)):
                    total += 1
                    spi = Spi(args.spidev, mode=0, speed=speed)
                    try:
                        lines, ok = wtw09_exchange(spi, irq, scale, pre)
                    finally:
                        spi.close()
                    if ok:
                        hits += 1
                    print("== %d kHz | x%.1f | %s   %s"
                          % (speed // 1000, scale, pname,
                             "*** RESPONDED ***" if ok else "silent"))
                    for line in lines:
                        print("     " + line)

        print("\nresponded %d/%d" % (hits, total))
    finally:
        rst.close()
        irq.close()


if __name__ == "__main__":
    main()
