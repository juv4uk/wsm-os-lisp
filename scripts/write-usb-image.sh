#!/usr/bin/env bash
# Write the pinned GPT/UEFI witness image to a USB stick.
#
# DESTRUCTIVE: the whole target device is overwritten.
# Usage: sudo ./scripts/write-usb-image.sh /dev/sdX [image]
set -euo pipefail

DEV=${1:-}
IMAGE=${2:-"$(cd "$(dirname "$0")/.." && pwd)/target/wsm-os-uefi.img"}

if [[ -z "$DEV" ]]; then
  echo "usage: sudo $0 /dev/sdX [image]" >&2
  echo "hint: pick the stick from 'lsblk' — do NOT pass a partition like /dev/sdX1" >&2
  exit 2
fi
if [[ ! -b "$DEV" ]]; then
  echo "refusing: '$DEV' is not a block device" >&2
  exit 2
fi
if [[ ! -s "$IMAGE" ]]; then
  echo "refusing: image '$IMAGE' missing or empty (build it first)" >&2
  exit 2
fi

# The witness image is 8 MiB. Anything huge is almost certainly the wrong disk.
img_bytes=$(stat -c %s "$IMAGE")
dev_bytes=$(blockdev --getsize64 "$DEV")
if (( dev_bytes > 64 * 1024 * 1024 * 1024 )); then
  echo "refusing: $DEV is $((dev_bytes / 1024 / 1024 / 1024)) GiB; witness image is $((img_bytes / 1024 / 1024)) MiB" >&2
  exit 3
fi
if (( dev_bytes < img_bytes )); then
  echo "refusing: $DEV ($dev_bytes bytes) is smaller than the image ($img_bytes bytes)" >&2
  exit 3
fi

echo "image : $IMAGE ($img_bytes bytes, sha256 $(sha256sum "$IMAGE" | awk '{print $1}'))"
echo "device: $DEV ($(lsblk -dno MODEL,SIZE "$DEV" 2>/dev/null || echo unknown) )"
echo
echo "This ERASES the entire device. Type the device path again to confirm:"
read -r confirm
if [[ "$confirm" != "$DEV" ]]; then
  echo "aborted" >&2
  exit 4
fi

sudo dd if="$IMAGE" of="$DEV" bs=4M conv=fsync status=progress
sync
echo "done: $DEV"
