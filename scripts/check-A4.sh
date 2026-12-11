#!/usr/bin/env bash
# A4 — verify all explicitly pinned UEFI image variance sources.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-build-variance.sh
