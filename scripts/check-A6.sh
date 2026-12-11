#!/usr/bin/env bash
# A6 — Pascal embedded toolchain probe followed by the single P2 parity gate.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/probe-fpc-embedded.sh
bash scripts/check-fpc-embedded-parity.sh
