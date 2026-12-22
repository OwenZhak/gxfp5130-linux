# Huawei MateBook X (WT-W09) — `GXFP3288:00` on Omarchy Linux

This repository includes an additive **`goodixtls`** `libfprint` driver for
direct-SPI Goodix sensors (`GXFP3288` / `GXFP5187`, `GF3288 + STM32F411`),
ported in-tree from `Sigfrodr/libfprint-goodixtls` — plus the `GXFP3288`
bring-up scripts and optional diagnostic kernel modules from the WT-W09
bring-up session — **without modifying the existing `GXFP5130` eSPI driver,
kernel module, or scripts**.

## Verified Hardware Details (MateBook X WT-W09)

- **ACPI / SPI device:** `GXFP3288:00` (`spi-GXFP3288:00` on `pxa2xx-spi.3` → `/dev/spidev0.0`)
- **PCI SPI controller:** `00:1e.3` Sunrise Point-LP `[8086:9d2a]`, BAR0 `0xa1235000`
- **GPIOs (`INT344B:00` / `/dev/gpiochip0`):**
  - Reset: line **`58`** (`UART0_RTSB`, active-LOW pulse: `0`=reset, `1`=run)
  - IRQ: line **`23`** (`ISH_GP_5`, active-LOW: idles `1`, drops to `0`)
- **SPI settings:** `SPI_MODE_0` (active-low CS; do **not** set `SPI_CS_HIGH`), `8` bits, `10 MHz`
- **Framing:** single-transfer header + body
- **Firmware observed:** `GF3288_ST411SEC_APP_10021` (same `GF3288 + STM32F411` family as `GXFP5187`)
- **Memory read (`0xF2`):** verified working on `APP_10021`

## Quick Start (Omarchy / Arch Linux)

1. **Install build & runtime dependencies:**
   ```sh
   sudo pacman -S --needed base-devel meson ninja glib2-devel libgusb libgudev openssl fprintd python
   ```

2. **Check prerequisites:**
   ```sh
   ./scripts/doctor-goodixtls.sh
   ```

3. **Build, run TLS-PSK unit tests, and install:**
   - **Option A — Direct build + TLS tests (recommended for debugging):**
     ```sh
     ./scripts/build-goodixtls.sh
     sudo ./scripts/install-goodixtls.sh --from-build
     ```
   - **Option B — Arch package (`makepkg`):**
     ```sh
     ./scripts/build-arch-goodixtls-package.sh
     sudo pacman -U config/arch-goodixtls/libfprint-goodixtls-*.pkg.tar.zst
     sudo ./scripts/install-goodixtls.sh
     ```

4. **Test enrollment and verification:**
   ```sh
   fprintd-enroll
   fprintd-verify
   ```
   Or check logs live:
   ```sh
   sudo journalctl -u fprintd -f
   ```

5. **Uninstall:**
   ```sh
   sudo ./scripts/uninstall-goodixtls.sh
   ```

## Bring-Up & Diagnostic Tools (`tools/goodixtls-matebook-x/`)

All tools from the WT-W09 bring-up are included as standalone files:

- `bind-spidev-wtw09.sh` — binds `spi-GXFP3288:00` to `spidev` and keeps `pxa2xx-spi.3` awake.
- `board.py` — discovers `GXFP*` spidev node and `INT34*` GPIO lines (fallback safe for non-CML boards).
- `probe_gxfp3288.py` — verified first-contact probe for `GXFP3288:00` (reads `GF3288_ST411SEC_APP_10021`).
- `sigfrodr_exact.py` — full sweep of reset polarity, speed, delay scale, and CS mode (reads full 6-byte ACK body).
- `probe_10021.py` — probes `0xF2` memory read at `0x20000000`, `0x20007f0c`, `0x20012d68`, custom `--addr`, or SRAM scan (`--scan-start` / `--scan-end`).
- `cshigh_repro.py`, `dialects.py`, `bruteforce.py` — low-level bus/protocol sweeps.
- `gx-recover.sh` — unbinds/rebinds `spidev` with a short GPIO reset pulse if the sensor wedges.
- `test-tls.c` — OpenSSL TLS-PSK interoperability test suite (run automatically by `build-goodixtls.sh`).
- `test-open.c` — minimal `libfprint` open smoke test.

Example `probe_10021.py` usage (after stopping `fprintd`):
```sh
sudo systemctl stop fprintd
sudo ./tools/goodixtls-matebook-x/bind-spidev-wtw09.sh
sudo python3 ./tools/goodixtls-matebook-x/probe_10021.py --spidev /dev/spidev0.0 --reset 58 --irq 23
# Optional SRAM scan for PSK candidates:
sudo python3 ./tools/goodixtls-matebook-x/probe_10021.py --spidev /dev/spidev0.0 --reset 58 --irq 23 \
  --scan-start 0x20000000 --scan-end 0x20018000 --scan-step 0x100
```

## Optional Diagnostic Kernel Modules (`kernel-goodixtls/`)

Contains the out-of-tree bring-up modules from `goodix-fingerprint-spi-linux`,
patched for `GXFP3288:00` (`lpss_phys=0xa1235000`, `cs_high`, `speed_hz`, and
`M=$(CURDIR)`):

- `kernel-goodixtls/gxfp-diag/` — diagnostic SPI driver exposing `/sys/kernel/debug/gxfp/`.
- `kernel-goodixtls/spisnoop/` — LPSS chip-select register sampler.

> Note: unload `gxfp` (`sudo rmmod gxfp`) and clear `driver_override` before
> binding `spidev` for `fprintd`.

## Environment Overrides

If `GF3288_ST411SEC_APP_10021` stores its 48-byte TLS-PSK at a different SRAM
address than the default `0x20007f0c` (for example `0x20012d68`), override it in
`/etc/systemd/system/fprintd.service.d/goodixtls.conf` without recompiling:

```ini
[Service]
Environment=GOODIXTLS_PSK_ADDR=0x20012d68
```

Then run:
```sh
sudo systemctl daemon-reload
sudo systemctl restart fprintd
```

Other supported overrides:
- `GOODIXTLS_RESET_CHIP` (default: `/dev/gpiochip0`)
- `GOODIXTLS_RESET_LINE` (default: `58`, or discovered from ACPI DSDT)
