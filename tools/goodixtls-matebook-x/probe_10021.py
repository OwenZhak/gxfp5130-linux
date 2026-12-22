#!/usr/bin/env python3
"""Probe GF3288_ST411SEC_APP_10021 on GXFP3288:00 for 0xF2 memory read / PSK candidates."""
import argparse
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import board
from gpio_raw import GpioLine
from spidev_raw import Spi

PREAMBLE = bytes.fromhex("0005000000000088")
FW_CMD = bytes.fromhex("a8030070dcb3")


def frame(ptype, body):
    n = len(body)
    h = bytes([ptype, n & 0xFF, (n >> 8) & 0xFF])
    return h + bytes([sum(h) & 0xFF]) + body


def cksum(data):
    return (0xAA - sum(data)) & 0xFF


def send_plain(spi, body):
    spi.duplex(frame(0xA0, PREAMBLE))
    time.sleep(0.008)
    spi.duplex(frame(0xA0, body))


def read_frame(spi, cap=512):
    hdr = spi.duplex(b"\xff" * 4)
    if hdr[0] not in (0xA0, 0xB0):
        return None, hdr
    if hdr[3] != (sum(hdr[:3]) & 0xFF):
        return None, hdr
    n = hdr[1] | (hdr[2] << 8)
    if n == 0 or n > cap:
        return None, hdr
    time.sleep(0.0002)
    return hdr[0], spi.duplex(b"\xff" * n)


def mem_read(spi, addr, length):
    a = addr - 0x08000000
    pkt = struct.pack("<BHII", 0xF2, 9, a, length)
    pkt += bytes([cksum(pkt)])
    send_plain(spi, pkt)
    time.sleep(0.010)
    ty, ack = read_frame(spi)
    time.sleep(0.008)
    ty2, data = read_frame(spi)
    if ty2 is None:
        return None, ack, data
    off = 3 if (data[0] >> 4) == 0xF else 0
    return data[off:off + length], ack, data


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    board.add_args(ap)
    ap.add_argument("--addr", action="append",
                    help="extra hex/dec SRAM address to read (repeatable)")
    ap.add_argument("--len", type=int, default=48,
                    help="bytes to read per address (default: 48)")
    ap.add_argument("--scan-start",
                    help="optional SRAM scan start address (e.g. 0x20000000)")
    ap.add_argument("--scan-end",
                    help="optional SRAM scan end address (e.g. 0x20018000)")
    ap.add_argument("--scan-step", type=lambda s: int(s, 0), default=0x100,
                    help="SRAM scan stride in bytes (default: 0x100)")
    ap.add_argument("--speed", type=int, default=1_000_000,
                    help="SPI clock in Hz (default: 1000000)")
    args = ap.parse_args()
    if os.geteuid() != 0:
        sys.exit("run as root")
    spidev, chip, rst_line, irq_line = board.resolve(args.spidev, args.reset, args.irq)
    if not spidev or rst_line is None:
        sys.exit("pass --spidev and --reset")

    en = GpioLine(chip, rst_line, output=True, value=0)
    time.sleep(0.05)
    en.set(1)
    time.sleep(0.6)

    spi = Spi(spidev, mode=0, speed=args.speed)
    try:
        send_plain(spi, FW_CMD)
        time.sleep(0.010)
        ty1, ack = read_frame(spi)
        time.sleep(0.005)
        ty2, fw = read_frame(spi)
        print("FW ack=%s  fw=%s" % (ack.hex(" "), fw[3:].split(b"\x00", 1)[0] if ty2 else fw.hex(" ")))

        targets = [
            ("SRAM_BASE (0x20000000)", 0x20000000),
            ("APP_11033 (0x20007f0c)", 0x20007f0c),
            ("APP_11034 (0x20012d68)", 0x20012d68),
        ]
        for raw in (args.addr or []):
            val = int(raw, 0)
            targets.append(("USER (0x%08x)" % val, val))

        for label, addr in targets:
            out, m_ack, raw = mem_read(spi, addr, args.len)
            if out is None:
                print("%-24s FAILED ack=%s raw=%s" % (label, m_ack.hex(" "), raw.hex(" ")))
            else:
                nz = sum(1 for b in out if b)
                print("%-24s len=%d nz=%d  %s" % (label, len(out), nz, out.hex(" ")))

        if args.scan_start and args.scan_end:
            start = int(args.scan_start, 0)
            end = int(args.scan_end, 0)
            print("\nScanning SRAM 0x%08x..0x%08x step=0x%x (showing >=44/%d non-zero bytes):"
                  % (start, end, args.scan_step, args.len))
            for addr in range(start, end, args.scan_step):
                out, _, _ = mem_read(spi, addr, args.len)
                if out is None:
                    continue
                nz = sum(1 for b in out if b)
                uniq = len(set(out))
                if nz >= max(1, args.len - 4) and uniq >= 24:
                    print("  0x%08x  nz=%2d  uniq=%2d  %s" % (addr, nz, uniq, out[:16].hex(" ")))
    finally:
        spi.close()
        en.close()


if __name__ == "__main__":
    main()
