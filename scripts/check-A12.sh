#!/usr/bin/env bash
# A12 — QEMU positive and negative tests for bounded GC root-map wire consumption.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v qemu-system-x86_64 >/dev/null || ! compgen -G '/usr/share/OVMF/OVMF_CODE*.fd' >/dev/null; then
  if ! sudo apt-get update || ! sudo apt-get install -y --no-install-recommends qemu-system-x86 ovmf mtools dosfstools gdisk binutils; then
    echo "A12-INFRA: unable to install QEMU/OVMF image dependencies" >&2
    exit 75
  fi
fi
bash scripts/check-A12-generation.sh
bash scripts/check-gc-root-map-wire.sh
