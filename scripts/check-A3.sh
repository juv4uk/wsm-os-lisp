#!/usr/bin/env bash
# A3 — verify the pinned target ABI projection against its exact upstream commit.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-target-abi-authority.sh
