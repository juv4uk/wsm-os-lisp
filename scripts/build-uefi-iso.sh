#!/usr/bin/env bash
# Build a UEFI (El Torito) ISO around the pinned GPT/ESP image, for boot
# loaders such as Ventoy that consume ISO files instead of raw disks.
#
# The ISO embeds the exact same FAT ESP (BOOTX64.EFI + kernel-x86_64), so the
# QEMU witness and the physical result stay the same artefact.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-$ROOT_DIR/target/wsm-os-uefi.img}"
OUT="${2:-$ROOT_DIR/target/wsm-os-uefi.iso}"

if [[ ! -s "$IMG" ]]; then
  echo "missing image: $IMG (run scripts/build-uefi-image.sh first)" >&2
  exit 2
fi

WORK=$(mktemp -d /tmp/wsm-iso.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

# ESP: partition 1 starts at LBA 2048, 12288 sectors (see build-uefi-image.sh).
ESP="$WORK/efi.img"
dd if="$IMG" of="$ESP" bs=512 skip=2048 count=12288 status=none
if ! file "$ESP" | grep -q 'FAT'; then
  echo "refusing: extracted partition 1 is not a FAT filesystem" >&2
  exit 3
fi

mkdir -p "$WORK/iso"
cp "$ESP" "$WORK/iso/efi.img"
cat > "$WORK/iso/README.txt" <<'EOF'
WSM-OS witness image (UEFI)
Boot the El Torito EFI image efi.img; it contains /EFI/BOOT/BOOTX64.EFI and
/kernel-x86_64. Serial transcript is authoritative; the kernel also mirrors it
to the UEFI framebuffer (see docs/GOP-CONSOLE.md in the source repository).
EOF

XORRISO=${XORRISO:-xorriso}
if ! command -v "$XORRISO" >/dev/null 2>&1; then
  echo "xorriso not found (needed for -eltorito-platform efi)" >&2
  echo "install xorriso, or set XORRISO=/path/to/xorriso" >&2
  exit 4
fi

"$XORRISO" -as mkisofs -quiet \
  -volid WSMOS \
  -eltorito-platform efi \
  -eltorito-boot efi.img \
  -no-emul-boot \
  -o "$OUT" \
  "$WORK/iso"

echo "$OUT"
