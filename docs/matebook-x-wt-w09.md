# Huawei MateBook X (WT-W09) — `GXFP3288:00` on Omarchy Linux

This repository now includes an additive **`goodixtls`** `libfprint` driver for
direct-SPI Goodix sensors (`GXFP3288` / `GXFP5187`, `GF3288 + STM32F411`),
ported in-tree from `Sigfrodr/libfprint-goodixtls` without modifying the
existing `GXFP5130` eSPI driver, kernel module, or scripts.

## Verified Hardware Details (MateBook X WT-W09)

- **ACPI / SPI device:** `GXFP3288:00` (`spi-GXFP3288:00` on `pxa2xx-spi.3` → `/dev/spidev0.0`)
- **GPIOs (`INT344B:00` / `/dev/gpiochip0`):**
  - Reset: line **`58`** (`UART0_RTSB`, active-LOW pulse)
  - IRQ: line **`23`** (`ISH_GP_5`, active-LOW)
- **SPI settings:** `SPI_MODE_0` (active-low CS; do **not** set `SPI_CS_HIGH`), `8` bits, `10 MHz`
- **Framing:** single-transfer header + body
- **Firmware observed:** `GF3288_ST411SEC_APP_10021` (same `GF3288 + STM32F411` family as `GXFP5187`)
- **Memory read (`0xF2`):** verified working on `APP_10021`

## Quick Start (Omarchy / Arch Linux)

1. **Install build & runtime dependencies:**
   ```sh
   sudo pacman -S --needed base-devel meson ninja glib2-devel libgusb libgudev openssl fprintd
   ```

2. **Check prerequisites:**
   ```sh
   ./scripts/doctor-goodixtls.sh
   ```

3. **Build and install (Arch package recommended):**
   ```sh
   ./scripts/build-arch-goodixtls-package.sh
   sudo pacman -U config/arch-goodixtls/libfprint-goodixtls-*.pkg.tar.zst
   sudo ./scripts/install-goodixtls.sh
   ```
   Or build directly without `makepkg`:
   ```sh
   ./scripts/build-goodixtls.sh
   sudo ./scripts/install-goodixtls.sh --from-build
   ```

4. **Enroll and verify:**
   ```sh
   fprintd-enroll
   fprintd-verify
   ```

5. **Uninstall:**
   ```sh
   sudo ./scripts/uninstall-goodixtls.sh
   ```

## Environment Overrides

If `GF3288_ST411SEC_APP_10021` needs a different SRAM PSK address than the
default `0x20007f0c` (for example `0x20012d68`), you can test without
recompiling by setting `GOODIXTLS_PSK_ADDR` in
`/etc/systemd/system/fprintd.service.d/goodixtls.conf`:

```ini
[Service]
Environment=GOODIXTLS_PSK_ADDR=0x20012d68
```

Then run `sudo systemctl daemon-reload && sudo systemctl restart fprintd`.

Other supported overrides:
- `GOODIXTLS_RESET_CHIP` (default: `/dev/gpiochip0`)
- `GOODIXTLS_RESET_LINE` (default: `58`, or discovered from ACPI DSDT)
