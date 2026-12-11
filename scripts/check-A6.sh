#!/usr/bin/env bash
# A6 — embedded Pascal value/OOM parity on the independently identified
# current FPC x86_64-embedded snapshot. Official repository pins are unchanged.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-fpc-current-snapshot-parity.sh
