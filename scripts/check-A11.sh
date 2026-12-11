#!/usr/bin/env bash
# A11 — verify exact Rust/WASI and ecosystem pin map without moving any pin.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-wasi-pin-map.sh
