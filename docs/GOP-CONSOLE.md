# GOP console / Консоль UEFI GOP

**Status:** active, bounded witness aid  
**Scope:** `src/fb_console.s`, `src/fb_font8x16.inc`  
**Non-goal:** this is not a terminal, not a driver, and not a new evidence class.

## 1. Why / Навіщо

The freestanding kernel writes its witness transcript to COM1 (16550 UART,
`0x3F8`) only. The graduation board (GIGABYTE GA-H170-Gaming 3) has no rear
DB-9 connector — only an internal 9-pin COM header — so a physical boot without
a USB-UART adapter would produce a blank screen and no observable result.

`fb_console.s` mirrors **every byte written to `serial_putc`** onto the UEFI
linear framebuffer that `bootloader 0.11.17` hands off in `BootInfo`, so the
same two transcript lines are visible on the monitor.

Serial output remains authoritative. The mirror is write-only and does not
change any byte sent to `0x3F8`, so `QEMU-BOOT-PARITY`, `FPC-PARITY` and
`P2_EMBEDDED_PARITY` are unaffected (verified after the change).

## 2. Measured `BootInfo` layout / виміряний лейаут

`bootloader_api =0.11.17`, `#[repr(C)]`. Offsets were measured by constructing
`FrameBufferInfo` and `FrameBuffer` with sentinel values in a host Rust program
and dumping their bytes, plus the already-documented
`physical_memory_offset @ 0x58` as a cross-check (`0x18 + 64 = 0x58`).

| Field | Offset | Type |
|---|---|---|
| `BootInfo.framebuffer.tag` | `0x18` | `u32` (`0` = Some, `1` = None) |
| `.buffer_start` (virtual) | `0x20` | `u64` |
| `.info.byte_len` | `0x28` | `u64` |
| `.info.width` | `0x30` | `u64` |
| `.info.height` | `0x38` | `u64` |
| `.info.pixel_format` | `0x40` | `u32` (`0` = Rgb, `1` = Bgr) |
| `.info.bytes_per_pixel` | `0x48` | `u64` |
| `.info.stride` | `0x50` | `u64` (pixels per scanline) |

`buffer_start` is a **virtual** address: `src/bootloader-config.bin` sets
`mappings.framebuffer = Dynamic`, and `bootloader-x86_64-common 0.11.17`
passes `mappings.framebuffer` (a `VirtAddr`) into `FrameBuffer::new`
(`src/lib.rs`, "Create bootinfo").

Sentinel dump excerpt (`FrameBufferInfo`, little-endian):

```
byte_len=0x1122334455667788 width=0x2122232425262728 height=0x3132333435363738
pixel_format=01 00 00 00 (Bgr)  bytes_per_pixel=0x4142434445464748  stride=0x5152535455565758
```

## 3. Behaviour / Поведінка

- `fb_console_init(&BootInfo)` runs in `_start` before `serial_init`.
  It is **fail-closed**: null `BootInfo`, `None` framebuffer, zero/absurd
  geometry or unsupported `bytes_per_pixel` leave `fb_ready = 0` and every
  later write becomes a no-op. It never faults the witness path.
- On success the owned region `min(byte_len, stride*bpp*height)` is cleared.
- `serial_putc` calls `fb_console_putc` first (registers preserved), then
  writes the byte to COM1 exactly as before.
- Glyphs: 8×16 from `Lat15-Fixed16.psf` (PSF1), ASCII `0x20..0x7E`,
  scaled ×2 → 16×32 px, margin 16 px, white on black.
- `\n` → next line, `\r` → column 0, other control bytes → space.
- Line wrap and vertical overflow wrap to the top (no scrolling); the witness
  transcript is two lines, so this bound is never reached in practice.
- Pixel writes support 1, 2, 3 and 4 bytes per pixel.

## 4. Evidence / Доказ

QEMU screendump of the pinned image, decoded glyph-by-glyph against the same
PSF font, matches the serial transcript exactly:

```
line1 EXACT | WSM-OS BOOT schema=1 arch=x86_64 status=ok
line2 EXACT | WSM-OS RESULT schema=1 value=(sym1 . sym2) status=ok
```

Reproduce:

```bash
. ~/.local/bin/sens-env.sh          # local QEMU/OVMF/Rust environment
./scripts/rebuild-and-run-qemu.sh  # serial gate, unchanged output
# then start QEMU with -monitor unix:/tmp/mon,server,nowait and:
#   screendump /tmp/wsm.ppm
```

## 5. Limits / Межі

- The framebuffer is a **display aid**, not evidence. The serial transcript
  stays the source of truth for `QEMU-BOOT-PARITY` and physical parity.
- Only ASCII 32..126; no unicode, no cursor, no scrollback, no colour.
- The console never reads the framebuffer and never touches MMIO/protocol
  state; it is not a GOP driver and calls no UEFI service after
  `ExitBootServices`.
- If the firmware hands off `framebuffer = None`, the screen stays as the
  firmware left it and only serial output exists.

- Fault-injection builds that assemble `src/entry.s` directly must also
  assemble and link `src/fb_console.s` (with `-I src` for its font include):
  the entry path references `fb_console_init` and `fb_console_putc` even when
  the handed-off framebuffer is absent. The console then remains a safe no-op.
