# Physical boot checklist — GIGABYTE GA-H170-Gaming 3 / Core i5-6400

**Goal:** promote the pinned artefact from `QEMU-BOOT-PARITY` to
`PHYSICAL-HARDWARE-PARITY` by booting `target/wsm-os-uefi.img` on the
graduation machine and observing the same two transcript lines.

Read `docs/GOP-CONSOLE.md` first: the kernel mirrors its serial transcript to
the UEFI framebuffer, so no UART adapter is required. Serial is still the
authoritative witness when an adapter is available.

---

## 1. Build the image

```bash
. ~/.local/bin/sens-env.sh
./scripts/build-uefi-image.sh artifacts/fixture.o target/wsm-os-uefi.img
```

The result is a deterministic 8 MiB GPT disk with one EFI System Partition
containing:

```
/EFI/BOOT/BOOTX64.EFI   # pinned bootloader 0.11.17 (artifacts/bootx64.efi)
/kernel-x86_64          # freshly built freestanding kernel ELF
```

Re-run the QEMU gate on the exact file you are about to write:

```bash
./scripts/rebuild-and-run-qemu.sh
# expect: WSM-OS BOOT ... status=ok
#         WSM-OS RESULT ... value=(sym1 . sym2) status=ok
```

## 2. Write the USB stick

Identify the device first (`lsblk`), then:

```bash
sudo ./scripts/write-usb-image.sh /dev/sdX target/wsm-os-uefi.img
```

The script refuses block devices larger than 64 GiB, asks for confirmation and
runs `sync`. Writing is destructive for the whole device.

## 3. Firmware settings (AMI Aptio V)

| Setting | Value |
|---|---|
| Secure Boot | **Disabled** (the image is unsigned) |
| Storage Boot Option Control | **UEFI** (or UEFI Only) |
| CSM / Legacy support | Disabled (UEFI-only path) |
| Fast Boot | Off (so USB is enumerated) |
| Primary display | **iGPU / onboard** — the kernel writes to the framebuffer UEFI hands off; a dGPU-only output may not be the one OVMF/AMI drives |

Boot with **F12** and pick the entry **with the `UEFI:` prefix**. A plain
entry is legacy/CSM and will not load `BOOTX64.EFI`.

## 4. Expected result

**On the monitor** (white text on black, two lines at the top-left):

```
WSM-OS BOOT schema=1 arch=x86_64 status=ok
WSM-OS RESULT schema=1 value=(sym1 . sym2) status=ok
```

**On serial** (optional, 115200 8N1, COM1 = `0x3F8`): byte-identical lines.

The internal 9-pin COM header is on the board, not on the rear panel. If you
use a USB-TTL adapter: connect **GND to GND**, adapter **RX to the header's TX
pin**, adapter **TX to the header's RX pin**, leave VCC unconnected, 3.3 V
levels. Check the board manual for the exact pin numbering before wiring.

## 5. If the screen stays blank

1. Boot menu entry really had the `UEFI:` prefix; CSM off.
2. Secure Boot disabled.
3. Monitor is on the iGPU output, not a discrete card.
4. In the serial log, `bootloader` prints
   `INFO : Framebuffer info: FrameBufferInfo { ... }` and
   `INFO : Map framebuffer`. If it says the framebuffer is absent, UEFI gave
   no GOP mode and only serial output exists.
5. If **serial also shows nothing** and the board resets or beeps, capture the
   POST code / try another USB stick — that is a platform issue, not the
   console.

## 6. Record the result

Copy the observed lines (screen photo or serial capture) into the issue that
tracks the physical run and attach:

- image SHA-256 (`sha256sum target/wsm-os-uefi.img`)
- board BIOS version
- whether output was screen, serial, or both
- exact text observed

Only then can the evidence class move from `QEMU-BOOT-PARITY` to
`PHYSICAL-HARDWARE-PARITY`; the QEMU gate stays mandatory for every rebuild.
