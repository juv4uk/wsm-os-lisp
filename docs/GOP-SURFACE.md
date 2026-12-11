# GOP pixel surface — Free Pascal target mechanism

**Status:** host FPC tests are the first acceptance gate. This unit is not yet wired into the UEFI boot path or a window compositor.

## Purpose

The repository already has a GOP transcript mirror in src/fb_console.s. That assembly console is intentionally a minimal, write-only ASCII witness. This Pascal unit adds a separately testable pixel surface over the same kind of borrowed framebuffer memory.

The surface does not allocate, free, or own the backing memory. It makes no UEFI calls and does not read firmware services. The caller supplies the virtual address and descriptor facts obtained from the measured BootInfo.framebuffer layout documented in GOP-CONSOLE.md.

## Descriptor contract

WsmGopSurfaceInit validates:

- non-null framebuffer address;
- non-zero width, height and stride, with stride >= width;
- dimensions representable by the signed drawing-coordinate API;
- RGB or BGR pixel order and 3 or 4 bytes per pixel;
- overflow-safe stride * bytes_per_pixel * height;
- backing byte_len large enough for every addressed row.

A rejected descriptor zeroes the record and leaves Ready = 0. The initial slice intentionally rejects 1/2-byte and unknown pixel formats rather than guessing their channel layout.

Stride is in pixels per scanline, not bytes. Row addressing is always:

    offset = (y * stride + x) * bytes_per_pixel

The fourth byte in a 32-bit pixel is written as zero (reserved channel, not alpha).

## Drawing contract

Coordinates are half-open: spans are [x1, x2) and rectangles are [x1, x2) x [y1, y2). The clip rectangle is also half-open and is intersected with screen bounds when installed. FillSpan and FillRect return the number of pixels actually written. All writes respect the borrowed byte length and validated stride geometry.

The unit contains only fixed records, scalar arithmetic, pointer access and FPC compiler intrinsics. It does not use SysUtils, classes, exceptions, heap allocation, threads or SENS semantics.

## Verification

scripts/test-gop-surface.pas checks RGB/BGR byte order, 24/32-bit pixels, padded scanlines, clipping, half-open fill counts, invalid descriptors and arithmetic overflow. It is compiled with FPC 3.3.1 by the independent hosted GUI test workflow.

A green host test is not a claim of QEMU rendering, physical GOP parity, a complete compositor or a SENS/FFI binding. Those are separate evidence gates.
