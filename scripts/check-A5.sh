#!/usr/bin/env bash
# A5 — rebuild twice and prove the pinned boot transcript under bounded QEMU.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v qemu-system-x86_64 >/dev/null || ! compgen -G '/usr/share/OVMF/OVMF_CODE*.fd' >/dev/null; then
  if ! sudo apt-get update || ! sudo apt-get install -y --no-install-recommends qemu-system-x86 ovmf mtools dosfstools gdisk binutils; then
    echo "A5-INFRA: unable to install QEMU/OVMF image dependencies" >&2
    exit 75
  fi
fi
bash scripts/check-m0-m1-boot-witness.sh
